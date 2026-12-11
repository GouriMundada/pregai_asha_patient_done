import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/screens/patient_registration_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  setUp(() {
    UserSession.currentRole = UserRole.patient;
    UserSession.currentUserId = 'patient-test-id';
    UserSession.accessToken = 'test-token';
  });

  tearDown(() {
    AuthApi.clientOverride = null;
    UserSession.currentRole = null;
    UserSession.currentUserId = '';
    UserSession.accessToken = null;
  });

  testWidgets('registration opens directory and selects after viewing profile',
      (tester) async {
    AuthApi.clientOverride = MockClient((request) async {
      if (request.url.path == '/api/doctors/directory') {
        return _json({
          'status': 'success',
          'data': [
            {
              'id': 'doctor-rakhi-id',
              'full_name': 'Rakhi',
              'specialization': 'Obstetrics',
              'qualification': 'MBBS, MD',
              'years_experience': 12,
              'hospital_or_clinic': 'Rural Clinic',
              'city': 'Pune',
              'state': 'Maharashtra',
              'languages_spoken': ['Hindi', 'Marathi'],
              'profile_approved': true,
            },
          ],
        });
      }
      if (request.url.path == '/api/doctors/directory/doctor-rakhi-id') {
        return _json({
          'status': 'success',
          'data': {
            'profile': {
              'id': 'doctor-rakhi-id',
              'full_name': 'Rakhi',
              'specialization': 'Obstetrics',
              'qualification': 'MBBS, MD',
              'years_experience': 12,
              'hospital_or_clinic': 'Rural Clinic',
              'clinic_type': 'Clinic',
              'address': 'Main Road',
              'city': 'Pune',
              'district': 'Pune',
              'state': 'Maharashtra',
              'pin_code': '411001',
              'languages_spoken': ['Hindi', 'Marathi'],
              'services_offered': ['ANC'],
              'consultation_fees': 500,
              'profile_approved': true,
            },
          },
        });
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(const MaterialApp(home: PatientRegistrationScreen()));
    expect(find.text('Doctor (optional)'), findsOneWidget);
    await tester.ensureVisible(find.text('Browse Doctor Directory'));
    await tester.tap(find.text('Browse Doctor Directory'));
    await tester.pumpAndSettle();

    expect(find.text('Rakhi'), findsOneWidget);
    expect(find.text('MBBS, MD'), findsOneWidget);
    expect(find.text('12 years experience'), findsOneWidget);
    expect(find.text('Rural Clinic'), findsOneWidget);
    expect(find.textContaining('@example.com'), findsNothing);

    await tester.ensureVisible(find.text('View Profile'));
    await tester.tap(find.text('View Profile'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('Select This Doctor'), findsOneWidget);
    expect(find.textContaining('411001'), findsOneWidget);
    await tester.ensureVisible(find.text('Select This Doctor'));
    await tester.tap(find.text('Select This Doctor'));
    await tester.pumpAndSettle();
    expect(find.text('Rakhi'), findsOneWidget);
  });

  testWidgets('directory explains when no approved Doctor profiles match',
      (tester) async {
    AuthApi.clientOverride = MockClient((_) async => _json({
          'status': 'success',
          'data': <dynamic>[],
        }));

    await tester.pumpWidget(const MaterialApp(home: PatientRegistrationScreen()));
    await tester.ensureVisible(find.text('Browse Doctor Directory'));
    await tester.tap(find.text('Browse Doctor Directory'));
    await tester.pumpAndSettle();
    expect(find.text('No approved Doctor profiles match these filters.'), findsOneWidget);
  });
}

http.Response _json(Map<String, dynamic> value, [int statusCode = 200]) =>
    http.Response(jsonEncode(value), statusCode,
        headers: {'content-type': 'application/json'});
