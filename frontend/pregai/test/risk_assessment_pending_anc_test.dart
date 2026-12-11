import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/localization/app_language.dart';
import 'package:pregai/screens/risk_assessment_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/services/sync_service.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  late _PendingAncRepository repository;
  var riskRequestCount = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    repository = _PendingAncRepository();
    riskRequestCount = 0;
    SyncService.repositoryForTesting = repository;
    UserSession.currentRole = UserRole.patient;
    UserSession.currentUserId = 'patient-user-1';
    UserSession.accessToken = 'test-token';
    await AppLanguage.instance.setLanguage('English');
    AuthApi.clientOverride = MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/api/health') {
        return http.Response(
            jsonEncode({'status': 'success', 'data': {}}), 200);
      }
      if (request.method == 'GET' && request.url.path == '/api/patients') {
        return http.Response(
          jsonEncode({
            'data': [
              {'id': 'patient-1', 'name': 'Rakhi Dagdiya', 'age': 28}
            ]
          }),
          200,
        );
      }
      if (request.method == 'GET' &&
          request.url.path == '/api/patients/patient-1') {
        return http.Response(
          jsonEncode({
            'data': {
              'id': 'patient-1',
              'name': 'Rakhi Dagdiya',
              'age': 28,
              'pregnancies': [
                {'id': 'pregnancy-1'}
              ],
              'anc_visits': <dynamic>[],
            }
          }),
          200,
        );
      }
      if (request.method == 'POST' &&
          request.url.path == '/api/risk-assessment') {
        riskRequestCount++;
        return http.Response(jsonEncode({'message': 'unexpected'}), 500);
      }
      return http.Response(jsonEncode({'message': 'unexpected request'}), 404);
    });
  });

  tearDown(() {
    AuthApi.clientOverride = null;
    SyncService.repositoryForTesting = PatientRepository();
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.accessToken = null;
  });

  testWidgets('pending ANC visit shows sync guidance and skips assessment',
      (tester) async {
    await tester.pumpWidget(AppLanguageScope(
      notifier: AppLanguage.instance,
      child: MaterialApp(
        home: RiskAssessmentScreen(
          patientId: 'patient-1',
          repository: repository,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Assess Saved Information'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('saved on this device but is still pending sync'),
      findsOneWidget,
    );
    expect(riskRequestCount, 0);
  });
}

class _PendingAncRepository extends PatientRepository {
  @override
  Future<List<Map<String, Object?>>> getPregnancies(String patientId) async => [
        {
          'id': 'pregnancy-1',
          'patient_id': patientId,
          'created_at': '2026-01-01T00:00:00Z',
        }
      ];

  @override
  Future<List<Map<String, Object?>>> getAncVisits(String patientId) async => [
        {
          'id': 'visit-local-1',
          'patient_id': patientId,
          'pregnancy_id': 'pregnancy-1',
          'visit_date': '2026-02-01',
          'visit_number': 1,
          'systolic_bp': 118,
          'diastolic_bp': 76,
          'sync_status': 'pending',
        }
      ];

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
      const [];

  @override
  Future<int> pendingSyncCount(
          {String? ownerUserId, String? recordType}) async =>
      1;

  @override
  Future<Duration?> nextSyncRetryDelay(String ownerUserId,
          {String? recordType}) async =>
      null;
}
