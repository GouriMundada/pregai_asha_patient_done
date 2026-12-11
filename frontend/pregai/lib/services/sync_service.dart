import 'dart:convert';
import 'dart:async';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import '../data/patient_repository.dart';
import '../session/user_session.dart';
import 'auth_api.dart';

class SyncSummary {
  final int attempted;
  final int synchronized;
  final int pending;
  final String? message;

  const SyncSummary(
      {required this.attempted,
      required this.synchronized,
      required this.pending,
      this.message});
}

/// Durable outbox runner. Records are only removed from the queue after a
/// successful authenticated API response. Parent records sync first.
class SyncService {
  SyncService._();
  static PatientRepository _repository = PatientRepository();
  static final StreamController<void> _syncEvents =
      StreamController<void>.broadcast();
  static Stream<void> get syncEvents => _syncEvents.stream;
  static set repositoryForTesting(PatientRepository repository) =>
      _repository = repository;
  static Future<SyncSummary>? _inFlight;
  static StreamSubscription<List<ConnectivityResult>>?
      _connectivitySubscription;
  static Timer? _retryTimer;
  static int _serverRetryCount = 0;

  static String _redactedResponseBody(
      String? responseBody, Map<String, dynamic>? payload) {
    if (responseBody == null || responseBody.isEmpty) return '<empty>';
    var result = responseBody;
    // Scrub all values originating in the queued record in case a backend
    // validation message echoes one. The request payload itself is never logged.
    for (final value in payload?.values ?? const []) {
      if (value == null) continue;
      final text = value.toString().trim();
      if (text.length < 3) continue;
      result = result.replaceAll(
          RegExp(RegExp.escape(text), caseSensitive: false), '[redacted]');
    }
    final accessToken = UserSession.accessToken;
    if (accessToken != null && accessToken.isNotEmpty) {
      result = result.replaceAll(accessToken, '[redacted token]');
    }
    result = result.replaceAll(
        RegExp(r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}', caseSensitive: false),
        '[redacted email]');
    result = result.replaceAll(
        RegExp(r'(?<!\d)[6-9]\d{9}(?!\d)'), '[redacted phone]');
    if (result.length > 2000) result = '${result.substring(0, 2000)}…';
    return result;
  }

  static void _logFailedRequest({
    required String type,
    required String recordId,
    required AuthApiException error,
    Map<String, dynamic>? payload,
  }) {
    final stage = switch (type) {
      'patient' => 'patient synchronization',
      'pregnancy' => 'pregnancy synchronization',
      'anc_visit' => 'ANC synchronization',
      _ => '$type synchronization',
    };
    debugPrint(
      '[sync] failed stage="$stage" record_type="$type" '
      'record_id="$recordId" http_status=${error.statusCode ?? 'unavailable'} '
      'backend_response=${_redactedResponseBody(error.responseBody, payload)}',
    );
  }

  static void startWatchingConnectivity() {
    if (UserSession.accessToken != null) unawaited(_syncWhenReachable());
    _connectivitySubscription ??=
        Connectivity().onConnectivityChanged.listen((results) {
      if (results.any((result) => result != ConnectivityResult.none) &&
          UserSession.accessToken != null) {
        unawaited(_syncWhenReachable());
      }
    }, onError: (_) {
      // Manual retry and app-resume synchronization remain available when the
      // platform connectivity plugin cannot provide a signal.
    });
  }

  static Future<void> stopWatchingConnectivity() async {
    await _connectivitySubscription?.cancel();
    _retryTimer?.cancel();
    _retryTimer = null;
    _connectivitySubscription = null;
  }

  static Future<void> _syncWhenReachable() async {
    if (UserSession.accessToken == null) return;
    if (await checkServer()) {
      _serverRetryCount = 0;
      await syncPending();
    } else {
      await _scheduleServerRetry();
    }
  }

  static Future<bool> checkServer() => AuthApi.serverHealthy();

  /// A manual action joins an automatic sync already in progress. This keeps
  /// the caller informed without launching a competing queue runner.
  static Future<SyncSummary> syncPending({bool retryFailed = false}) {
    final active = _inFlight;
    if (active != null) return active;

    late final Future<SyncSummary> run;
    run = _runSync(retryFailed: retryFailed).whenComplete(() {
      if (identical(_inFlight, run)) _inFlight = null;
    });
    _inFlight = run;
    return run;
  }

  static Future<SyncSummary> _runSync({required bool retryFailed}) async {
    // Doctors sync assigned-patient ANC visits and preferences they update;
    // ASHA workers and patients use their existing identity-bound queue scope.
    final recordType =
        UserSession.isDoctor ? 'anc_visit|nutrition_preference' : null;
    if (UserSession.accessToken == null) {
      return SyncSummary(
          attempted: 0,
          synchronized: 0,
          pending: await _repository.pendingSyncCount(
              ownerUserId: UserSession.currentUserId, recordType: recordType),
          message:
              'Sign in to sync saved records. Pending data remains on this device.');
    }
    var attempted = 0;
    var synchronized = 0;
    var backendAvailable = true;
    int? activeJobId;
    var activeRetryCount = 0;
    String? message;
    try {
      if (retryFailed) {
        await _repository.retryFailedSyncJobs(
            ownerUserId: UserSession.currentUserId);
      }
      if (!await checkServer()) {
        backendAvailable = false;
        message =
            'The server is unavailable. Saved records remain queued for retry.';
        return SyncSummary(
          attempted: attempted,
          synchronized: synchronized,
          pending: await _repository.pendingSyncCount(
              ownerUserId: UserSession.currentUserId, recordType: recordType),
          message: message,
        );
      }
      await _repository.recoverInterruptedSyncJobs(
          ownerUserId: UserSession.currentUserId);
      final jobs = await _repository.pendingSyncJobs(
          limit: 100,
          ownerUserId: UserSession.currentUserId,
          recordType: recordType);
      for (final job in jobs) {
        final jobId = job['id'] as int;
        final type = job['record_type'].toString();
        final recordId = job['record_id'].toString();
        Map<String, dynamic>? payload;
        try {
          final decoded = jsonDecode(job['payload'].toString());
          if (decoded is Map<String, dynamic>) payload = decoded;
        } on FormatException {
          payload = null;
        }
        if (payload == null) {
          if (!await _repository.claimSyncJob(jobId)) continue;
          activeJobId = jobId;
          activeRetryCount = job['retry_count'] as int;
          attempted++;
          await _repository.markSyncFailed(
              jobId, activeRetryCount, 'Saved record data could not be read.',
              permanent: true);
          activeJobId = null;
          message =
              'A saved record needs attention. Other records remain queued.';
          break;
        }
        if (!UserSession.isDoctor &&
            (type == 'pregnancy' || type == 'anc_visit') &&
            !await _repository.syncDependenciesSatisfied(type, payload,
                ownerUserId: UserSession.currentUserId)) {
          message =
              'A related patient or pregnancy is still waiting to sync. The dependent record remains queued.';
          break;
        }
        if (!await _repository.claimSyncJob(jobId)) continue;
        activeJobId = jobId;
        activeRetryCount = job['retry_count'] as int;
        attempted++;
        try {
          if (type == 'patient' && payload.containsKey('email')) {
            final normalizedEmail =
                PatientRepository.normalizeOptionalEmail(payload['email']);
            if (normalizedEmail != payload['email']) {
              payload['email'] = normalizedEmail;
              // Persist placeholder cleanup in the existing queue row. If
              // the request fails, this same job is retried with null email.
              await _repository.updateSyncJobPayload(jobId, payload);
              await _repository.normalizeLocalPatientEmailPlaceholder(recordId);
            }
          }
          await AuthApi.syncRecord(type: type, id: recordId, payload: payload);
          await _repository.markSynchronized(jobId, type, recordId,
              ownerUserId: UserSession.currentUserId);
          activeJobId = null;
          synchronized++;
        } on AuthApiException catch (e) {
          _logFailedRequest(
            type: type,
            recordId: recordId,
            error: e,
            payload: payload,
          );
          final safeMessage = e.statusCode == 401 || e.statusCode == 403
              ? 'Sign in with an authorized account to sync this record.'
              : e.statusCode != null &&
                      e.statusCode! >= 400 &&
                      e.statusCode! < 500
                  ? 'The server rejected a saved record. Check its required fields and access.'
                  : 'The server is unavailable. The record remains queued for retry.';
          await _repository.markSyncFailed(
              jobId, job['retry_count'] as int, safeMessage,
              permanent: e.statusCode != null &&
                  e.statusCode! >= 400 &&
                  e.statusCode! < 500);
          activeJobId = null;
          message = safeMessage;
          // Later queue items may depend on the failed patient or pregnancy.
          break;
        } on Exception {
          await _repository.markSyncFailed(jobId, job['retry_count'] as int,
              'Synchronization failed unexpectedly. The record is still saved on this device.');
          activeJobId = null;
          message = 'Synchronization failed. Saved records remain queued.';
          break;
        }
      }
      if (synchronized > 0 &&
          await _repository.pendingSyncCount(
                  ownerUserId: UserSession.currentUserId,
                  recordType: recordType) ==
              0) {
        await _repository.recordSuccessfulSync(
            ownerUserId: UserSession.currentUserId);
      }
    } catch (_) {
      message =
          'Synchronization could not finish. Saved records remain on this device.';
      if (activeJobId != null) {
        try {
          await _repository.markSyncFailed(
            activeJobId,
            activeRetryCount,
            'Synchronization was interrupted. The saved record will be retried.',
          );
        } catch (error) {
          debugPrint('[sync] could not release a claimed queue record '
              '(record_id=$activeJobId, error=${error.runtimeType}); '
              'stale-job recovery will retry it later');
        }
      }
    } finally {
      _syncEvents.add(null);
      if (backendAvailable) {
        unawaited(_scheduleRetry());
      } else {
        unawaited(_scheduleServerRetry());
      }
    }
    return SyncSummary(
        attempted: attempted,
        synchronized: synchronized,
        pending: await _repository.pendingSyncCount(
            ownerUserId: UserSession.currentUserId, recordType: recordType),
        message: message);
  }

  static Future<void> _scheduleRetry() async {
    _retryTimer?.cancel();
    if (UserSession.accessToken == null) return;
    final delay = await _repository.nextSyncRetryDelay(
      UserSession.currentUserId,
      recordType:
          UserSession.isDoctor ? 'anc_visit|nutrition_preference' : null,
    );
    if (delay == null) return;
    _retryTimer = Timer(
      Duration(milliseconds: max(1000, delay.inMilliseconds)),
      () => unawaited(_syncWhenReachable()),
    );
  }

  static Future<void> _scheduleServerRetry() async {
    _retryTimer?.cancel();
    if (UserSession.accessToken == null ||
        !await _repository.hasRetryableJobs(
          UserSession.currentUserId,
          recordType:
              UserSession.isDoctor ? 'anc_visit|nutrition_preference' : null,
        )) {
      return;
    }
    final delaySeconds = min(300, 2 << min(_serverRetryCount, 7));
    _serverRetryCount++;
    _retryTimer = Timer(
        Duration(seconds: delaySeconds), () => unawaited(_syncWhenReachable()));
  }
}
