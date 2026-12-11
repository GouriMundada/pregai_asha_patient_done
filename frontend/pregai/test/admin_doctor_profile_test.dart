import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/screens/admin_dashboard_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  const doctor = <String, dynamic>{
    'id': 'doctor-1',
    'full_name': 'Dr. Asha Rao',
    'email': 'asha@example.com',
    'phone': '+91 98765 43210',
    'qualification': 'MBBS, MD',
    'specialization': 'Obstetrics',
    'medical_registration_number': 'MMC-2020-123',
    'state_medical_council': 'Maharashtra Medical Council',
    'registration_year': 2015,
    'years_experience': 10,
    'additional_qualifications': 'Fellowship in maternal care',
    'hospital_or_clinic': 'Rural Clinic',
    'clinic_type': 'Clinic',
    'address': 'Main Road',
    'state': 'Maharashtra',
    'district': 'Pune',
    'city': 'Pune',
    'locality': 'Market area',
    'pin_code': '411001',
    'consultation_timings': '9am to 1pm',
    'working_days': '["Monday", "Tuesday"]',
    'languages_spoken': '["Hindi", "Marathi"]',
    'services_offered': '["ANC", "Maternal care"]',
    'profile_completion': 100,
    'approval_status': 'legacy',
    'is_active': true,
    'verification_history': <dynamic>[],
  };

  setUp(() {
    UserSession.currentRole = UserRole.admin;
    UserSession.currentUserId = 'admin-1';
    UserSession.accessToken = 'test-token';
  });

  tearDown(() {
    AuthApi.clientOverride = null;
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.accessToken = null;
  });

  testWidgets('Admin can open full profile and request more information',
      (tester) async {
    final requestPaths = <String>[];
    Map<String, dynamic>? requestBody;
    AuthApi.clientOverride = MockClient((request) async {
      requestPaths.add(request.url.path);
      if (request.method == 'GET' && request.url.path == '/api/admin/doctors') {
        return _json({
          'status': 'success',
          'data': [doctor]
        });
      }
      if (request.method == 'GET' &&
          request.url.path == '/api/admin/doctors/doctor-1') {
        return _json({
          'status': 'success',
          'data': {'doctor': doctor}
        });
      }
      if (request.method == 'POST' &&
          request.url.path == '/api/admin/doctors/doctor-1/verification') {
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return _json({
          'status': 'success',
          'data': {'doctor': doctor}
        });
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(const MaterialApp(home: AdminDashboardScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Existing Doctor – Review Pending'), findsOneWidget);
    expect(find.text('View Full Profile'), findsOneWidget);
    await tester.tap(find.text('View Full Profile'));
    await tester.pumpAndSettle();

    expect(find.text('Dr. Asha Rao'), findsOneWidget);
    expect(find.text('Maharashtra Medical Council'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pumpAndSettle();
    }
    expect(
        find.textContaining(
            'does not mean official medical credentials were verified'),
        findsOneWidget);
    await tester.tap(find.text('Request Additional Information'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField), 'Confirm clinic registration details.');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(requestPaths, contains('/api/admin/doctors/doctor-1/verification'));
    expect(requestBody, {
      'action': 'additional_documents',
      'reason': 'Confirm clinic registration details.',
    });
  });

  testWidgets(
      'profile view warns when required professional information is missing',
      (tester) async {
    final incomplete = <String, dynamic>{
      ...doctor,
      'qualification': null,
      'medical_registration_number': null,
      'state_medical_council': null,
      'registration_year': null,
      'profile_completion': 25,
    };
    AuthApi.clientOverride = MockClient((request) async {
      if (request.url.path == '/api/admin/doctors') {
        return _json({
          'status': 'success',
          'data': [incomplete]
        });
      }
      if (request.url.path == '/api/admin/doctors/doctor-1') {
        return _json({
          'status': 'success',
          'data': {'doctor': incomplete}
        });
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(const MaterialApp(home: AdminDashboardScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View Full Profile'));
    await tester.pumpAndSettle();

    expect(find.text('Important professional information is missing'),
        findsOneWidget);
    expect(
      find.textContaining('Medical qualification'),
      findsNWidgets(2),
    );
  });
}

http.Response _json(Map<String, dynamic> value) => http.Response(
      jsonEncode(value),
      200,
      headers: {'content-type': 'application/json'},
    );
