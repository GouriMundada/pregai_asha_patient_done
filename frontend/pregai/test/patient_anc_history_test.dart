import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/screens/patient_details_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  setUp(() {
    UserSession.currentRole = UserRole.ashaWorker;
    UserSession.currentUserId = 'asha-1';
    UserSession.accessToken = 'test-token';
    AuthApi.clientOverride = MockClient((request) async {
      if (request.method == 'GET' &&
          request.url.path == '/api/patients/patient-1') {
        return http.Response(
          jsonEncode({
            'status': 'success',
            'data': {
              'patient': {
                'id': 'patient-1',
                'name': 'ANC History Patient',
                'age': 26,
                'phone': '9999999999',
                'address': 'Village',
                'preferred_language': 'Hindi',
                'pregnancies': [
                  {'id': 'pregnancy-1', 'gestational_age_weeks': 24}
                ],
                'anc_visits': [
                  {
                    'id': 'visit-1',
                    'visit_date': '2026-11-20',
                    'visit_number': 2,
                    'gestational_age_weeks': 24,
                    'systolic_bp': 130,
                    'diastolic_bp': 85,
                    'maternal_heart_rate': 82,
                    'fetal_heart_rate': 140,
                    'weight': 60,
                    'temperature': 36.8,
                    'hemoglobin': 10.5,
                    'urine_protein': 'Negative',
                    'blood_glucose': 88,
                    'blood_glucose_type': 'fasting',
                    'symptoms': '["nausea"]',
                    'decreased_fetal_movement': false,
                    'severe_headache_blurred_vision': false,
                    'epigastric_ruq_pain': false,
                    'vaginal_bleeding': false,
                    'fluid_leakage': false,
                    'notes': 'Follow up in two weeks',
                  }
                ],
                'risk_assessments': [],
              }
            }
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
  });

  tearDown(() {
    AuthApi.clientOverride = null;
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.accessToken = null;
  });

  testWidgets('ANC Visit History displays every saved measurement',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PatientDetailsScreen(
        patientId: 'patient-1',
        repository: _EmptyPatientRepository(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('ANC History Patient'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(find.textContaining('2026-11-20'), findsOneWidget);
    await tester.ensureVisible(find.text('View History'));
    await tester.tap(find.text('View History'));
    await tester.pumpAndSettle();

    for (final value in [
      '2026-11-20',
      '130/85 mmHg',
      '24 weeks',
      '82 bpm',
      '140 bpm',
      '60 kg',
      '36.8 °C',
      '10.5 g/dL',
      'Negative',
      '88 (fasting) mg/dL',
      'nausea',
      'Follow up in two weeks',
    ]) {
      expect(find.textContaining(value), findsWidgets, reason: value);
    }
  });
}

class _EmptyPatientRepository extends PatientRepository {
  @override
  Future<Map<String, Object?>?> getRegistration(String patientId,
          {required String ownerUserId}) async =>
      null;

  @override
  Future<List<Map<String, Object?>>> getPregnancies(String patientId) async =>
      const [];

  @override
  Future<List<Map<String, Object?>>> getAncVisits(String patientId) async =>
      const [];
}
