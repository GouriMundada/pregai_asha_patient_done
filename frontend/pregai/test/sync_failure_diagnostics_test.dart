import 'dart:convert';

import 'package:flutter/foundation.dart' as foundation;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/services/sync_service.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  late _DiagnosticsRepository repository;
  var responseStatus = 422;
  final logs = <String>[];
  late foundation.DebugPrintCallback previousDebugPrint;

  setUp(() {
    repository = _DiagnosticsRepository();
    responseStatus = 422;
    logs.clear();
    previousDebugPrint = foundation.debugPrint;
    foundation.debugPrint = (message, {wrapWidth}) {
      if (message != null) logs.add(message);
    };
    SyncService.repositoryForTesting = repository;
    UserSession.currentRole = UserRole.ashaWorker;
    UserSession.currentUserId = 'asha-diagnostic-test';
    UserSession.accessToken = 'private-test-token';
    AuthApi.clientOverride = MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/api/health') {
        return http.Response(
            jsonEncode({
              'data': {'database_available': true}
            }),
            200);
      }
      if (request.method == 'PUT') {
        return http.Response(
          jsonEncode({
            'status': 'error',
            'message': 'Invalid phone number 9876543210',
          }),
          responseStatus,
        );
      }
      return http.Response('{}', 404);
    });
  });

  tearDown(() {
    foundation.debugPrint = previousDebugPrint;
    AuthApi.clientOverride = null;
    SyncService.repositoryForTesting = PatientRepository();
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.accessToken = null;
  });

  test('logs status, response, stage and ID without logging personal data',
      () async {
    for (final entry in const [
      ('patient', 'patient-diagnostic-1', 'patient synchronization'),
      ('pregnancy', 'pregnancy-diagnostic-1', 'pregnancy synchronization'),
      ('anc_visit', 'anc-diagnostic-1', 'ANC synchronization'),
    ]) {
      repository.jobs = [_job(entry.$1, entry.$2)];
      await SyncService.syncPending();

      final log = logs.lastWhere((entry) => entry.startsWith('[sync] '));
      expect(log, contains('record_type="${entry.$1}"'));
      expect(log, contains('record_id="${entry.$2}"'));
      expect(log, contains('stage="${entry.$3}"'));
      expect(log, contains('http_status=422'));
      expect(log, contains('Invalid phone number'));
      expect(log, contains('[redacted]'));
      expect(log, isNot(contains('9876543210')));
      expect(log, isNot(contains('private-test-token')));
      expect(repository.jobs, hasLength(1),
          reason: 'Failed record remains queued for retry/inspection.');
    }
    expect(logs.where((entry) => entry.startsWith('[sync] ')), hasLength(3));
  });

  test('HTTP 503 is logged and remains retryable, unlike a permanent 4xx',
      () async {
    repository.jobs = [_job('patient', 'patient-503')];
    responseStatus = 503;

    final summary = await SyncService.syncPending();

    final syncLog = logs.singleWhere((entry) => entry.startsWith('[sync] '));
    expect(syncLog, contains('http_status=503'));
    expect(syncLog, contains('Invalid phone number'));
    expect(summary.message, contains('server is unavailable'));
    expect(repository.jobs, hasLength(1));
    expect(repository.permanentFailureIds, isEmpty);
    expect(repository.retryFailureIds, contains(1));
  });
}

Map<String, Object?> _job(String type, String id) => {
      'id': 1,
      'record_type': type,
      'record_id': id,
      'retry_count': 0,
      'payload': jsonEncode({
        'name': 'Test Patient',
        'phone': '9876543210',
        'patient_id': 'patient-diagnostic-1',
      }),
    };

class _DiagnosticsRepository extends PatientRepository {
  List<Map<String, Object?>> jobs = [];
  final Set<int> permanentFailureIds = {};
  final Set<int> retryFailureIds = {};

  @override
  Future<int> recoverInterruptedSyncJobs(
          {required String ownerUserId,
          Duration lease = const Duration(minutes: 2)}) async =>
      0;

  @override
  Future<List<Map<String, Object?>>> pendingSyncJobs(
          {int limit = 20,
          required String ownerUserId,
          String? recordType}) async =>
      List.of(jobs);

  @override
  Future<bool> claimSyncJob(int jobId) async => true;

  @override
  Future<bool> syncDependenciesSatisfied(
          String recordType, Map<String, dynamic> payload,
          {required String ownerUserId}) async =>
      true;

  @override
  Future<void> markSynchronized(int jobId, String recordType, String recordId,
      {required String ownerUserId}) async {
    jobs.removeWhere((job) => job['id'] == jobId);
  }

  @override
  Future<void> markSyncFailed(int jobId, int retryCount, String safeError,
      {bool permanent = false}) async {
    (permanent ? permanentFailureIds : retryFailureIds).add(jobId);
  }

  @override
  Future<int> pendingSyncCount(
          {String? ownerUserId, String? recordType}) async =>
      jobs.length;

  @override
  Future<Duration?> nextSyncRetryDelay(String ownerUserId,
          {String? recordType}) async =>
      null;

  @override
  Future<bool> hasRetryableJobs(String ownerUserId,
          {String? recordType}) async =>
      false;
}
