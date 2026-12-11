import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/services/sync_service.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  late _SyncRepository repository;
  late List<String> putPaths;

  setUp(() {
    repository = _SyncRepository();
    putPaths = [];
    SyncService.repositoryForTesting = repository;
    UserSession.currentRole = UserRole.doctor;
    UserSession.currentUserId = 'doctor-1';
    UserSession.accessToken = 'test-token';
    AuthApi.clientOverride = MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/api/health') {
        return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {'database_available': true},
            }),
            200);
      }
      if (request.method == 'PUT') {
        putPaths.add(request.url.path);
        return http.Response(
            jsonEncode({'status': 'success', 'data': {}}), 200);
      }
      return http.Response('{}', 404);
    });
  });

  tearDown(() {
    AuthApi.clientOverride = null;
    SyncService.repositoryForTesting = PatientRepository();
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.accessToken = null;
  });

  test('Doctor synchronization sends ANC visits only through assignment API',
      () async {
    final result = await SyncService.syncPending();

    expect(result.synchronized, 1);
    expect(repository.requestedRecordType, 'anc_visit|nutrition_preference');
    expect(putPaths, ['/api/anc-visits/visit-1']);
    expect(repository.markedAsSynced, isTrue);
  });
}

class _SyncRepository extends PatientRepository {
  String? requestedRecordType;
  bool markedAsSynced = false;

  @override
  Future<int> recoverInterruptedSyncJobs(
          {required String ownerUserId,
          Duration lease = const Duration(minutes: 2)}) async =>
      0;

  @override
  Future<List<Map<String, Object?>>> pendingSyncJobs({
    int limit = 20,
    required String ownerUserId,
    String? recordType,
  }) async {
    requestedRecordType = recordType;
    return [
      {
        'id': 1,
        'record_type': 'anc_visit',
        'record_id': 'visit-1',
        'retry_count': 0,
        'payload': jsonEncode({
          'patient_id': 'patient-1',
          'pregnancy_id': 'pregnancy-1',
          'systolic_bp': 130,
          'diastolic_bp': 85,
          'weight': 60,
          'hemoglobin': 10.5,
        }),
      }
    ];
  }

  @override
  Future<bool> claimSyncJob(int jobId) async => true;

  @override
  Future<void> markSynchronized(
    int jobId,
    String recordType,
    String recordId, {
    required String ownerUserId,
  }) async {
    markedAsSynced = recordType == 'anc_visit' && recordId == 'visit-1';
  }

  @override
  Future<void> recordSuccessfulSync({
    required String ownerUserId,
    DateTime? completedAt,
  }) async {}

  @override
  Future<int> pendingSyncCount(
          {String? ownerUserId, String? recordType}) async =>
      0;

  @override
  Future<Duration?> nextSyncRetryDelay(String ownerUserId,
          {String? recordType}) async =>
      null;
}
