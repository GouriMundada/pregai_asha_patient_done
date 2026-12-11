import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/screens/sync_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/services/sync_service.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  late _QueueRepository repository;

  test('optional email placeholders normalize to null and real email survives',
      () {
    expect(PatientRepository.normalizeOptionalEmail(null), isNull);
    expect(PatientRepository.normalizeOptionalEmail(''), isNull);
    expect(PatientRepository.normalizeOptionalEmail('   '), isNull);
    expect(PatientRepository.normalizeOptionalEmail('none'), isNull);
    expect(PatientRepository.normalizeOptionalEmail(' None '), isNull);
    expect(PatientRepository.normalizeOptionalEmail('null'), isNull);
    expect(PatientRepository.normalizeOptionalEmail('Person@Example.test'),
        'person@example.test');
  });

  setUp(() {
    repository = _QueueRepository();
    SyncService.repositoryForTesting = repository;
    UserSession.currentRole = UserRole.ashaWorker;
    UserSession.currentUserId = 'sync-lock-worker';
    UserSession.accessToken = 'sync-lock-test-token';
  });

  tearDown(() async {
    await SyncService.stopWatchingConnectivity();
    AuthApi.clientOverride = null;
    SyncService.repositoryForTesting = PatientRepository();
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.accessToken = null;
  });

  test('failed HTTP 503 remains queued and a later run releases the lock',
      () async {
    repository.jobs = [_job(1)];
    var putCalls = 0;
    _installClient((request) async {
      if (request.method == 'GET') return _health();
      putCalls++;
      return _response(putCalls == 1 ? 503 : 200);
    });

    final failed = await SyncService.syncPending();
    expect(failed.pending, 1);
    expect(repository.jobs.single['status'], 'retry');
    expect(repository.failureWrites, 1);

    final retried = await SyncService.syncPending(retryFailed: true);
    expect(retried.synchronized, 1);
    expect(retried.pending, 0);
    expect(repository.jobs, isEmpty);
    expect(putCalls, 2);
  });

  test('interrupted syncing job is recovered before queue selection', () async {
    repository.jobs = [_job(1, status: 'syncing')];
    _installClient((request) async =>
        request.method == 'GET' ? _health() : _response(200));

    final summary = await SyncService.syncPending();

    expect(repository.recoveryCalls, 1);
    expect(summary.synchronized, 1);
    expect(repository.jobs, isEmpty);
  });

  test('unexpected failure to mark a claimed job retries it and unlocks',
      () async {
    repository.jobs = [_job(1)];
    repository.failFirstFailureWrite = true;
    _installClient((request) async =>
        request.method == 'GET' ? _health() : _response(503));

    final first = await SyncService.syncPending();
    expect(first.pending, 1);
    expect(repository.jobs.single['status'], 'retry');
    expect(repository.failureWrites, 2,
        reason: 'The outer failure path attempts to release the claim.');

    _installClient((request) async =>
        request.method == 'GET' ? _health() : _response(200));
    final second = await SyncService.syncPending();
    expect(second.synchronized, 1);
    expect(repository.jobs, isEmpty);
  });

  test('retryable HTTP failure is automatically retried', () async {
    repository.jobs = [_job(1)];
    repository.retryDelay = Duration.zero;
    var putCalls = 0;
    final secondPut = Completer<void>();
    _installClient((request) async {
      if (request.method == 'GET') return _health();
      putCalls++;
      if (putCalls == 1) return _response(503);
      if (!secondPut.isCompleted) secondPut.complete();
      return _response(200);
    });

    final first = await SyncService.syncPending();
    expect(first.pending, 1);
    await secondPut.future.timeout(const Duration(seconds: 4));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(putCalls, 2);
    expect(repository.jobs, isEmpty);
    expect(repository.successfulSyncs, 1);
  });

  test('literal none email is persisted as null before patient retry',
      () async {
    repository.jobs = [
      _job(1, payload: {
        'id': 'sync-lock-patient-1',
        'name': 'Test Patient',
        'age': 25,
        'phone': '9000000001',
        'address': 'Test Village',
        'preferred_language': 'English',
        'email': 'none',
      }),
    ];
    Map<String, dynamic>? sentPayload;
    _installClient((request) async {
      if (request.method == 'GET') return _health();
      sentPayload = jsonDecode(request.body) as Map<String, dynamic>;
      return _response(503);
    });

    final summary = await SyncService.syncPending();

    expect(summary.pending, 1);
    expect(sentPayload?['email'], isNull);
    expect(repository.jobs.single['status'], 'retry');
    final queuedPayload =
        jsonDecode(repository.jobs.single['payload']! as String)
            as Map<String, dynamic>;
    expect(queuedPayload['email'], isNull,
        reason: 'The same queued job retries with normalized null email.');
    expect(queuedPayload['id'], 'sync-lock-patient-1');
  });

  test('patient pregnancy and ANC synchronize in parent-first order', () async {
    repository.jobs = [
      _job(3, type: 'anc_visit'),
      _job(2, type: 'pregnancy'),
      _job(1, type: 'patient'),
    ];
    final requestPaths = <String>[];
    _installClient((request) async {
      if (request.method == 'GET') return _health();
      requestPaths.add(request.url.path);
      return _response(200);
    });

    final summary = await SyncService.syncPending();

    expect(summary.synchronized, 3);
    expect(summary.pending, 0);
    expect(requestPaths, [
      '/api/patients/sync-lock-patient-1',
      '/api/pregnancies/sync-lock-pregnancy-2',
      '/api/anc-visits/sync-lock-anc_visit-3',
    ]);
    expect(repository.synchronizedTypes, ['patient', 'pregnancy', 'anc_visit']);
  });

  test('dependent records stay queued after patient synchronization fails',
      () async {
    repository.jobs = [
      _job(1, type: 'patient'),
      _job(2, type: 'pregnancy'),
      _job(3, type: 'anc_visit'),
    ];
    repository.enforceDependencies = true;
    var putCalls = 0;
    _installClient((request) async {
      if (request.method == 'GET') return _health();
      putCalls++;
      return _response(422);
    });

    final first = await SyncService.syncPending();
    expect(first.pending, 3);
    expect(putCalls, 1);
    expect(repository.jobs.map((job) => job['status']), [
      'failed',
      'pending',
      'pending',
    ]);

    final second = await SyncService.syncPending();
    expect(second.pending, 3);
    expect(putCalls, 1,
        reason: 'Unconfirmed parent IDs prevent pregnancy and ANC PUTs.');
    expect(repository.jobs[1]['status'], 'pending');
    expect(repository.jobs[2]['status'], 'pending');
  });

  testWidgets('manual Sync Now joins the active automatic sync',
      (tester) async {
    repository.jobs = [_job(1)];
    final requestStarted = Completer<void>();
    final responseGate = Completer<http.Response>();
    var putCalls = 0;
    _installClient((request) async {
      if (request.method == 'GET') return _health();
      putCalls++;
      if (!requestStarted.isCompleted) requestStarted.complete();
      return responseGate.future;
    });

    // This represents the automatic connectivity-triggered run.
    final automaticRun = SyncService.syncPending();
    await requestStarted.future;

    await tester.pumpWidget(MaterialApp(
      home: SyncScreen(
        repository: _StatusRepository(),
        backendCheck: () async => true,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sync Now'));
    await tester.pump();

    expect(putCalls, 1);
    expect(repository.retryFailedCalls, 0,
        reason: 'Manual retry must not mutate queue state mid-run.');

    responseGate.complete(_response(503));
    await automaticRun;
    await tester.pumpAndSettle();

    expect(repository.jobs.single['status'], 'retry');
    expect(find.textContaining('already running'), findsNothing);
    expect(find.textContaining('server is unavailable'), findsOneWidget);
  });
}

void _installClient(Future<http.Response> Function(http.Request) handler) {
  AuthApi.clientOverride = MockClient(handler);
}

http.Response _health() => http.Response(
      jsonEncode({
        'status': 'success',
        'data': {'database_available': true},
      }),
      200,
    );

http.Response _response(int status) => http.Response(
      jsonEncode({
        'status': status >= 200 && status < 300 ? 'success' : 'error',
        'data': <String, Object?>{},
        if (status >= 400) 'message': 'Temporary test failure',
      }),
      status,
    );

Map<String, Object?> _job(int id,
        {String status = 'pending',
        String type = 'patient',
        Map<String, dynamic>? payload}) =>
    {
      'id': id,
      'record_type': type,
      'record_id': _recordId(type, id),
      'retry_count': 0,
      'status': status,
      'payload': jsonEncode(payload ??
          {
            'id': 'sync-lock-patient-$id',
            'name': 'Test Patient',
            'age': 25,
            'phone': '9000000001',
            'address': 'Test Village',
            'preferred_language': 'English',
            if (type == 'pregnancy') 'patient_id': 'sync-lock-patient-1',
            if (type == 'anc_visit') ...{
              'patient_id': 'sync-lock-patient-1',
              'pregnancy_id': 'sync-lock-pregnancy-2',
            },
          }),
    };

String _recordId(String type, int id) =>
    type == 'patient' ? 'sync-lock-patient-$id' : 'sync-lock-$type-$id';

class _QueueRepository extends PatientRepository {
  List<Map<String, Object?>> jobs = [];
  int recoveryCalls = 0;
  int failureWrites = 0;
  int retryFailedCalls = 0;
  int successfulSyncs = 0;
  bool enforceDependencies = false;
  final List<String> synchronizedTypes = [];
  bool failFirstFailureWrite = false;
  Duration? retryDelay;

  @override
  Future<int> pendingSyncCount(
          {String? ownerUserId, String? recordType}) async =>
      jobs.length;

  @override
  Future<List<Map<String, Object?>>> pendingSyncJobs(
      {int limit = 20, required String ownerUserId, String? recordType}) async {
    final selected = jobs
        .where((job) => job['status'] == 'pending' || job['status'] == 'retry')
        .toList()
      ..sort((a, b) {
        const priority = {'patient': 0, 'pregnancy': 1, 'anc_visit': 2};
        final byType = (priority[a['record_type']] ?? 3)
            .compareTo(priority[b['record_type']] ?? 3);
        return byType != 0
            ? byType
            : (a['id'] as int).compareTo(b['id'] as int);
      });
    return selected.take(limit).toList();
  }

  @override
  Future<bool> syncDependenciesSatisfied(
      String recordType, Map<String, dynamic> payload,
      {required String ownerUserId}) async {
    if (!enforceDependencies || recordType == 'patient') return true;
    if (recordType == 'pregnancy') {
      return synchronizedTypes.contains('patient');
    }
    if (recordType == 'anc_visit') {
      return synchronizedTypes.contains('pregnancy');
    }
    return true;
  }

  @override
  Future<void> updateSyncJobPayload(
      int jobId, Map<String, dynamic> payload) async {
    jobs.firstWhere((item) => item['id'] == jobId)['payload'] =
        jsonEncode(payload);
  }

  @override
  Future<void> normalizeLocalPatientEmailPlaceholder(String patientId) async {}

  @override
  Future<bool> claimSyncJob(int jobId) async {
    final job = jobs.firstWhere((item) => item['id'] == jobId);
    if (job['status'] != 'pending' && job['status'] != 'retry') return false;
    job['status'] = 'syncing';
    return true;
  }

  @override
  Future<int> recoverInterruptedSyncJobs({
    required String ownerUserId,
    Duration lease = const Duration(minutes: 2),
  }) async {
    recoveryCalls++;
    for (final job in jobs.where((item) => item['status'] == 'syncing')) {
      job['status'] = 'retry';
    }
    return recoveryCalls;
  }

  @override
  Future<void> markSyncFailed(int jobId, int retryCount, String safeError,
      {bool permanent = false}) async {
    failureWrites++;
    if (failFirstFailureWrite && failureWrites == 1) {
      throw StateError('simulated local queue write failure');
    }
    final job = jobs.firstWhere((item) => item['id'] == jobId);
    job['status'] = permanent ? 'failed' : 'retry';
    job['retry_count'] = retryCount + 1;
  }

  @override
  Future<void> markSynchronized(int jobId, String recordType, String recordId,
      {required String ownerUserId}) async {
    synchronizedTypes.add(recordType);
    jobs.removeWhere((item) => item['id'] == jobId);
  }

  @override
  Future<void> retryFailedSyncJobs({required String ownerUserId}) async {
    retryFailedCalls++;
    for (final job in jobs.where((item) => item['status'] == 'failed')) {
      job['status'] = 'retry';
      job['retry_count'] = 0;
    }
  }

  @override
  Future<Duration?> nextSyncRetryDelay(String ownerUserId,
          {String? recordType}) async =>
      jobs.any((job) => job['status'] == 'retry') ? retryDelay : null;

  @override
  Future<bool> hasRetryableJobs(String ownerUserId,
          {String? recordType}) async =>
      jobs.any((job) => job['status'] == 'pending' || job['status'] == 'retry');

  @override
  Future<void> recordSuccessfulSync({
    required String ownerUserId,
    DateTime? completedAt,
  }) async {
    successfulSyncs++;
  }
}

class _StatusRepository extends PatientRepository {
  @override
  Future<int> pendingSyncCount(
          {String? ownerUserId, String? recordType}) async =>
      1;

  @override
  Future<String?> lastSuccessfulSync({required String ownerUserId}) async =>
      null;
}
