import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/localization/app_language.dart';
import 'package:pregai/screens/patient_dashboard_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('English');
    UserSession.currentRole = UserRole.patient;
    UserSession.currentUserId = 'patient-user-1';
    UserSession.currentUserName = 'Asha';
    UserSession.currentUserEmail = 'asha@example.com';
    UserSession.currentPatientId = 'patient-record-1';
    UserSession.accessToken = 'test-token';
  });

  tearDown(() {
    AuthApi.clientOverride = null;
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.currentUserEmail = '';
    UserSession.currentPatientId = null;
    UserSession.accessToken = null;
  });

  testWidgets(
      'shows all saved ANC records with newest first and clinical notes',
      (tester) async {
    AuthApi.clientOverride = MockClient((request) async {
      expect(request.url.path, '/api/patients/me');
      return http.Response(
        jsonEncode({
          'data': {
            'id': 'patient-record-1',
            'name': 'Asha',
            'age': 28,
            'phone': '9876543210',
            'address': 'Village Road',
            'preferred_language': 'English',
            'pregnancies': [
              {
                'lmp': '2025-12-29',
                'gestational_age_weeks': 28,
                'edd': '2026-10-05',
                'pregnancy_type': 'Singleton',
              }
            ],
            // Deliberately older-first so the dashboard must order records.
            'anc_visits': [
              {
                'visit_number': 1,
                'visit_date': '2026-04-10',
                'notes': 'Earlier follow-up note',
              },
              {
                'visit_number': 2,
                'visit_date': '2026-06-15',
                'gestational_age_weeks': 28,
                'systolic_bp': 118,
                'diastolic_bp': 76,
                'maternal_heart_rate': 78,
                'fetal_heart_rate': 140,
                'weight': 60.5,
                'temperature': 36.7,
                'hemoglobin': 12.1,
                'urine_protein': 'Negative',
                'blood_glucose': 88,
                'blood_glucose_type': 'fasting',
                'symptoms': '["fatigue", "back pain"]',
                'vaginal_bleeding': false,
                'fluid_leakage': false,
                'notes': 'Most recent clinical note',
              },
            ],
            'risk_assessments': [
              {'risk_level': 'Low', 'assessed_at': '2026-06-15'},
            ],
          }
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(AppLanguageScope(
      notifier: AppLanguage.instance,
      child: MaterialApp(
        home: PatientDashboardScreen(repository: _FakePatientRepository()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('My Health Records'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('My Health Records'), findsOneWidget);
    expect(find.text('My Personalized Diet Plan'), findsOneWidget);
    expect(find.text('Latest ANC Visit'), findsNothing);
    expect(find.textContaining('Visit date: 2026-06-15'), findsOneWidget);
    expect(find.textContaining('Blood pressure: 118/76 mmHg'), findsOneWidget);
    expect(find.textContaining('Hemoglobin (g/dL): 12.1'), findsOneWidget);
    expect(find.textContaining('Symptoms: fatigue, back pain'), findsOneWidget);
    expect(find.textContaining('Clinical Notes: Most recent clinical note'),
        findsOneWidget);
    expect(find.textContaining('Clinical Notes: Earlier follow-up note'),
        findsOneWidget);
    final newestY = tester
        .getTopLeft(
            find.textContaining('Clinical Notes: Most recent clinical note'))
        .dy;
    final olderY = tester
        .getTopLeft(
            find.textContaining('Clinical Notes: Earlier follow-up note'))
        .dy;
    expect(newestY, lessThan(olderY));

    await tester.scrollUntilVisible(find.text('Pregnancy Information'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Pregnancy Information'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Risk Assessment'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Risk Assessment'), findsOneWidget);
  });

  testWidgets('shows a clear empty state when the patient has no visits',
      (tester) async {
    AuthApi.clientOverride = MockClient((_) async => http.Response(
          jsonEncode({
            'data': {
              'id': 'patient-record-1',
              'name': 'Asha',
              'pregnancies': [],
              'anc_visits': [],
              'risk_assessments': [],
            }
          }),
          200,
          headers: {'content-type': 'application/json'},
        ));

    await tester.pumpWidget(AppLanguageScope(
      notifier: AppLanguage.instance,
      child: MaterialApp(
        home: PatientDashboardScreen(repository: _FakePatientRepository()),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('My Health Records'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('My Health Records'), findsOneWidget);
    expect(find.text('No health records have been saved yet.'), findsOneWidget);
    expect(find.text('Latest ANC Visit'), findsNothing);
  });

  testWidgets(
      'merges a patient-scoped locally saved ANC visit when API has not synced it',
      (tester) async {
    AuthApi.clientOverride = MockClient((request) async {
      expect(request.url.path, '/api/patients/me');
      return http.Response(
        jsonEncode({
          'data': {
            'id': 'patient-record-1',
            'name': 'Asha',
            'anc_visits': <dynamic>[],
            'pregnancies': <dynamic>[],
            'risk_assessments': <dynamic>[],
          }
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final repository = _FakePatientRepository(localVisits: {
      'patient-record-1': [
        {
          'id': 'local-visit-1',
          'patient_id': 'patient-record-1',
          'visit_date': '2026-11-20',
          'visit_number': 1,
          'systolic_bp': 130,
          'diastolic_bp': 85,
          'weight': 60,
          'hemoglobin': 10.5,
          'sync_status': 'pending',
        },
        {
          'id': 'wrong-patient-visit',
          'patient_id': 'some-other-patient',
          'visit_date': '2026-11-21',
          'visit_number': 2,
          'hemoglobin': 4.0,
        },
      ],
    });

    await tester.pumpWidget(AppLanguageScope(
      notifier: AppLanguage.instance,
      child: MaterialApp(
        home: PatientDashboardScreen(repository: repository),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('My Health Records'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(repository.requestedPatientIds, ['patient-record-1']);
    expect(find.text('ANC Visit 1'), findsOneWidget);
    expect(find.text('ANC Visit 2'), findsNothing);
    expect(find.textContaining('Blood pressure: 130/85 mmHg'), findsOneWidget);
    expect(find.textContaining('Weight (kg): 60'), findsOneWidget);
    expect(find.textContaining('Hemoglobin (g/dL): 10.5'), findsOneWidget);
    expect(find.text('No health records have been saved yet.'), findsNothing);
  });

  testWidgets(
      'shows the current patient local ANC visit when the health API is unavailable',
      (tester) async {
    AuthApi.clientOverride = MockClient((request) async {
      expect(request.url.path, '/api/patients/me');
      return http.Response(
        jsonEncode({'message': 'Service unavailable'}),
        503,
        headers: {'content-type': 'application/json'},
      );
    });
    final repository = _FakePatientRepository(
      registrations: {
        'patient-record-1': {
          'record_uuid': 'patient-record-1',
          'owner_user_id': 'patient-user-1',
          'name': 'Rakhiiiii Dagdiya',
          'age': 35,
          'phone': '8329486521',
          'address': 'Mukan Sunar Road',
          'preferred_language': 'English',
        },
      },
      localVisits: {
        'patient-record-1': [
          {
            'id': 'rakhiiiii-anc-visit-1',
            'patient_id': 'patient-record-1',
            'pregnancy_id': 'rakhiiiii-pregnancy-1',
            'visit_date': '2026-11-20',
            'visit_number': 1,
            'systolic_bp': 130,
            'diastolic_bp': 85,
            'weight': 60,
            'hemoglobin': 10.5,
            'sync_status': 'pending',
          },
        ],
      },
    );

    await tester.pumpWidget(AppLanguageScope(
      notifier: AppLanguage.instance,
      child: MaterialApp(
        home: PatientDashboardScreen(repository: repository),
      ),
    ));
    await tester.pumpAndSettle();

    expect(repository.requestedPatientIds, ['patient-record-1']);
    expect(find.textContaining('Rakhiiiii Dagdiya'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('My Health Records'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('ANC Visit 1'), findsOneWidget);
    expect(find.textContaining('Visit date: 2026-11-20'), findsOneWidget);
    expect(find.textContaining('Blood pressure: 130/85 mmHg'), findsOneWidget);
    expect(find.textContaining('Weight (kg): 60'), findsOneWidget);
    expect(find.textContaining('Hemoglobin (g/dL): 10.5'), findsOneWidget);
    expect(find.text('No health records have been saved yet.'), findsNothing);
  });
}

class _FakePatientRepository extends PatientRepository {
  final Map<String, List<Map<String, Object?>>> localVisits;
  final Map<String, Map<String, Object?>> registrations;
  final List<String> requestedPatientIds = [];

  _FakePatientRepository({
    this.localVisits = const {},
    this.registrations = const {},
  });

  @override
  Future<Map<String, Object?>?> getRegistration(String patientId,
      {required String ownerUserId}) async {
    final registration = registrations[patientId];
    if (registration?['owner_user_id'] != ownerUserId) return null;
    return registration;
  }

  @override
  Future<Map<String, Object?>?> getRegistrationByEmail(String email,
          {required String ownerUserId}) async =>
      null;

  @override
  Future<List<Map<String, Object?>>> getAncVisits(String patientId) async {
    requestedPatientIds.add(patientId);
    return localVisits[patientId] ?? const [];
  }

  @override
  Future<List<Map<String, Object?>>> getPregnancies(String patientId) async =>
      const [];
}
