import 'dart:convert';
import 'dart:async';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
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
  static final PatientRepository _repository = PatientRepository();
  static bool _running = false;
  static StreamSubscription<List<ConnectivityResult>>?
      _connectivitySubscription;
  static Timer? _retryTimer;
  static int _serverRetryCount = 0;

  static void startWatchingConnectivity() {
    if (UserSession.isDoctor) return;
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

  static Future<SyncSummary> syncPending() async {
    if (UserSession.isDoctor) {
      return const SyncSummary(
        attempted: 0,
        synchronized: 0,
        pending: 0,
        message: 'Synchronization is not available for Doctor accounts.',
      );
    }
    if (_running) {
      return SyncSummary(
          attempted: 0,
          synchronized: 0,
          pending: await _repository.pendingSyncCount(
              ownerUserId: UserSession.currentUserId),
          message: 'A synchronization is already running.');
    }
    if (UserSession.accessToken == null) {
      return SyncSummary(
          attempted: 0,
          synchronized: 0,
          pending: await _repository.pendingSyncCount(
              ownerUserId: UserSession.currentUserId),
          message:
              'Sign in to sync saved records. Pending data remains on this device.');
    }
    _running = true;
    var attempted = 0;
    var synchronized = 0;
    var backendAvailable = true;
    String? message;
    try {
      if (!await checkServer()) {
        backendAvailable = false;
        message =
            'The server is unavailable. Saved records remain queued for retry.';
        return SyncSummary(
          attempted: attempted,
          synchronized: synchronized,
          pending: await _repository.pendingSyncCount(
              ownerUserId: UserSession.currentUserId),
          message: message,
        );
      }
      await _repository.recoverInterruptedSyncJobs(
          ownerUserId: UserSession.currentUserId);
      final jobs = await _repository.pendingSyncJobs(
          limit: 100, ownerUserId: UserSession.currentUserId);
      for (final job in jobs) {
        final jobId = job['id'] as int;
        if (!await _repository.claimSyncJob(jobId)) continue;
        attempted++;
        final type = job['record_type'].toString();
        final recordId = job['record_id'].toString();
        try {
          final payload = jsonDecode(job['payload'].toString());
          if (payload is! Map<String, dynamic>) {
            await _repository.markSyncFailed(jobId, job['retry_count'] as int,
                'Saved record data could not be read.',
                permanent: true);
            message =
                'A saved record needs attention. Other records remain queued.';
            break;
          }
          await AuthApi.syncRecord(type: type, id: recordId, payload: payload);
          await _repository.markSynchronized(jobId, type, recordId,
              ownerUserId: UserSession.currentUserId);
          synchronized++;
        } on AuthApiException catch (e) {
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
          message = safeMessage;
          // Later queue items may depend on the failed patient or pregnancy.
          break;
        } on FormatException {
          await _repository.markSyncFailed(jobId, job['retry_count'] as int,
              'Saved record data could not be read.',
              permanent: true);
          message =
              'A saved record needs attention. Other records remain queued.';
          break;
        } on Exception {
          await _repository.markSyncFailed(jobId, job['retry_count'] as int,
              'Synchronization failed unexpectedly. The record is still saved on this device.');
          message = 'Synchronization failed. Saved records remain queued.';
          break;
        }
      }
    } catch (_) {
      message =
          'Synchronization could not finish. Saved records remain on this device.';
    } finally {
      _running = false;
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
            ownerUserId: UserSession.currentUserId),
        message: message);
  }

  static Future<void> _scheduleRetry() async {
    _retryTimer?.cancel();
    if (UserSession.accessToken == null) return;
    final delay =
        await _repository.nextSyncRetryDelay(UserSession.currentUserId);
    if (delay == null) return;
    _retryTimer = Timer(
      Duration(milliseconds: max(1000, delay.inMilliseconds)),
      () => unawaited(_syncWhenReachable()),
    );
  }

  static Future<void> _scheduleServerRetry() async {
    _retryTimer?.cancel();
    if (UserSession.accessToken == null ||
        !await _repository.hasRetryableJobs(UserSession.currentUserId)) {
      return;
    }
    final delaySeconds = min(300, 2 << min(_serverRetryCount, 7));
    _serverRetryCount++;
    _retryTimer = Timer(
        Duration(seconds: delaySeconds), () => unawaited(_syncWhenReachable()));
  }
}
