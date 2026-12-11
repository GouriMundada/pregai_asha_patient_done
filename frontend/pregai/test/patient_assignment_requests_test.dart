import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/screens/doctor_dashboard_screen.dart';
import 'package:pregai/screens/patient_assignment_requests_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  late List<String> postedPaths;

  setUp(() {
    postedPaths = [];
    UserSession.currentRole = UserRole.doctor;
    UserSession.currentUserId = 'doctor-1';
    UserSession.accessToken = 'test-token';
    AuthApi.clientOverride = MockClient((request) async {
      if (request.method == 'GET' && request.url.path == '/api/doctors/me/profile') {
        return http.Response(jsonEncode({
          'status': 'success',
          'data': {'profile': {'approval_status': 'approved', 'is_active': true, 'profile_completion': 100}},
        }), 200);
      }
      if (request.method == 'GET' &&
          request.url.path.endsWith('/patient-assignment-requests')) {
        return http.Response(
          jsonEncode({
            'status': 'success',
            'data': [
              {
                'id': 'assignment-1',
                'patient_name': 'Patient One',
                'requested_at': '2026-11-20T10:00:00Z',
              },
              {
                'id': 'assignment-2',
                'patient_name': 'Patient Two',
                'requested_at': '2026-11-19T10:00:00Z',
              },
            ],
          }),
          200,
        );
      }
      if (request.method == 'POST') {
        postedPaths.add(request.url.path);
        return http.Response(
            jsonEncode({
              'status': 'success',
              'data': {'status': 'ok'}
            }),
            200);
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

  testWidgets('lists minimal patient requests and supports accept and reject',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: PatientAssignmentRequestsScreen(),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Patient Assignment Requests'), findsOneWidget);
    expect(find.text('Patient One'), findsOneWidget);
    expect(find.text('Patient Two'), findsOneWidget);
    expect(find.textContaining('20/11/2026'), findsOneWidget);
    expect(find.textContaining('19/11/2026'), findsOneWidget);
    expect(find.text('Accept'), findsNWidgets(2));
    expect(find.text('Reject'), findsNWidgets(2));

    await tester.tap(find.widgetWithText(OutlinedButton, 'Reject').last);
    await tester.pumpAndSettle();
    expect(find.text('Patient Two'), findsNothing);
    expect(
        postedPaths, contains('/api/patient-assignments/assignment-2/reject'));

    await tester.tap(find.widgetWithText(FilledButton, 'Accept').first);
    await tester.pumpAndSettle();
    expect(find.text('Patient One'), findsNothing);
    expect(
        postedPaths, contains('/api/patient-assignments/assignment-1/accept'));
  });

  testWidgets('Doctor Dashboard shows the pending request count',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DoctorDashboardScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Patient Assignment Requests'), findsOneWidget);
    expect(find.text('2 pending requests'), findsOneWidget);
  });
}
