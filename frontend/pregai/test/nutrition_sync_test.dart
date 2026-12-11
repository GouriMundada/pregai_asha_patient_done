import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/services/sync_service.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  late _NutritionSyncRepository repository;
  late String? syncedPath;

  setUp(() {
    repository = _NutritionSyncRepository();
    syncedPath = null;
    SyncService.repositoryForTesting = repository;
    UserSession.currentRole = UserRole.patient;
    UserSession.currentUserId = 'patient-user-1';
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
        syncedPath = request.url.path;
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

  test('patient preference outbox item synchronizes to its own patient path',
      () async {
    final result = await SyncService.syncPending();
    expect(result.synchronized, 1);
    expect(syncedPath, '/api/patients/patient-1/nutrition-preferences');
    expect(repository.synced, isTrue);
  });
}

class _NutritionSyncRepository extends PatientRepository {
  bool synced = false;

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
      [
        {
          'id': 4,
          'record_type': 'nutrition_preference',
          'record_id': 'patient-1',
          'retry_count': 0,
          'payload': jsonEncode({
            'patient_id': 'patient-1',
            'dietary_pattern': 'vegan',
            'allergies': 'peanuts',
          }),
        }
      ];

  @override
  Future<bool> claimSyncJob(int jobId) async => true;

  @override
  Future<void> markSynchronized(int jobId, String recordType, String recordId,
      {required String ownerUserId}) async {
    synced = recordType == 'nutrition_preference' && recordId == 'patient-1';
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
