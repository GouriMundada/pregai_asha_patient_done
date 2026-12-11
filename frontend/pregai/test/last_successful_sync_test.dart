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
  late _SyncRepository repository;
  var failOnCall = <int>{};
  var putCall = 0;
  var backendUnavailable = false;

  setUp(() {
    repository = _SyncRepository();
    failOnCall = {};
    putCall = 0;
    backendUnavailable = false;
    SyncService.repositoryForTesting = repository;
    UserSession.currentRole = UserRole.ashaWorker;
    UserSession.currentUserId = 'asha-sync-test';
    UserSession.accessToken = 'test-token';
    AuthApi.clientOverride = MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/api/health') {
        return http.Response(
            jsonEncode({
              'status': backendUnavailable ? 'error' : 'success',
              'data': {'database_available': !backendUnavailable},
            }),
            backendUnavailable ? 503 : 200);
      }
      if (request.method == 'PUT') {
        putCall++;
        if (failOnCall.contains(putCall)) {
          return http.Response(
              jsonEncode({'status': 'error', 'message': 'Rejected'}), 422);
        }
        return http.Response(jsonEncode({'data': {}}), 200);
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

  test('stores last sync only after all records receive server confirmation',
      () async {
    repository.jobs = [_job(1)];

    final result = await SyncService.syncPending();

    expect(result.synchronized, 1);
    expect(result.pending, 0);
    expect(repository.lastSyncedAt, isNotNull);
  });

  test('does not update last sync when synchronization fails', () async {
    repository.jobs = [_job(1)];
    failOnCall = {1};

    final result = await SyncService.syncPending();

    expect(result.pending, 1);
    expect(repository.lastSyncedAt, isNull);
    expect(repository.failedIds, contains(1));
  });

  test('does not update last sync after a partially completed batch', () async {
    repository.jobs = [_job(1), _job(2)];
    failOnCall = {2};

    final result = await SyncService.syncPending();

    expect(result.synchronized, 1);
    expect(result.pending, 1);
    expect(repository.lastSyncedAt, isNull);
  });

  test('does not update last sync when backend is unavailable', () async {
    repository.jobs = [_job(1)];
    backendUnavailable = true;

    final result = await SyncService.syncPending();

    expect(result.attempted, 0);
    expect(result.pending, 1);
    expect(repository.lastSyncedAt, isNull);
  });

  testWidgets('shows Never synced when no sync has completed', (tester) async {
    await _openStatus(tester, repository);

    expect(find.text('Never synced'), findsOneWidget);
  });

  testWidgets('saved last sync remains visible after screen is reopened',
      (tester) async {
    final expected = DateTime(2026, 12, 11, 22, 55).toUtc().toIso8601String();
    repository.lastSyncedAt = expected;

    await _openStatus(tester, repository);
    expect(
        find.text(_format(DateTime.parse(expected).toLocal())), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await _openStatus(tester, repository);
    expect(
        find.text(_format(DateTime.parse(expected).toLocal())), findsOneWidget);
  });
}

Map<String, Object?> _job(int id) => {
      'id': id,
      'record_type': 'patient',
      'record_id': 'patient-$id',
      'retry_count': 0,
      'payload': jsonEncode({
        'name': 'Test Patient',
        'age': 25,
        'phone': '9876543210',
        'address': 'Test Village',
        'preferred_language': 'English',
      }),
    };

String _format(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
  final minute = date.minute.toString().padLeft(2, '0');
  return '${date.day} ${months[date.month - 1]} ${date.year}, '
      '$hour:$minute ${date.hour < 12 ? 'AM' : 'PM'}';
}

Future<void> _openStatus(
    WidgetTester tester, _SyncRepository repository) async {
  await tester.pumpWidget(MaterialApp(
    home: SyncScreen(
      repository: repository,
      backendCheck: () async => true,
    ),
  ));
  await tester.pumpAndSettle();
}

class _SyncRepository extends PatientRepository {
  List<Map<String, Object?>> jobs = [];
  final Set<int> failedIds = {};
  String? lastSyncedAt;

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
  Future<void> markSynchronized(int jobId, String recordType, String recordId,
      {required String ownerUserId}) async {
    jobs.removeWhere((job) => job['id'] == jobId);
  }

  @override
  Future<void> markSyncFailed(int jobId, int retryCount, String safeError,
      {bool permanent = false}) async {
    failedIds.add(jobId);
  }

  @override
  Future<int> pendingSyncCount(
          {String? ownerUserId, String? recordType}) async =>
      jobs.length;

  @override
  Future<String?> lastSuccessfulSync({required String ownerUserId}) async =>
      lastSyncedAt;

  @override
  Future<void> recordSuccessfulSync({
    required String ownerUserId,
    DateTime? completedAt,
  }) async {
    lastSyncedAt = (completedAt ?? DateTime.now().toUtc()).toIso8601String();
  }

  @override
  Future<Duration?> nextSyncRetryDelay(String ownerUserId,
          {String? recordType}) async =>
      null;

  @override
  Future<bool> hasRetryableJobs(String ownerUserId,
          {String? recordType}) async =>
      false;
}
