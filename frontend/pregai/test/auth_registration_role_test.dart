import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/models/user_role.dart';
import 'package:pregai/screens/role_selection_screen.dart';
import 'package:pregai/screens/sign_up_screen.dart';
import 'package:pregai/screens/login_screen.dart';
import 'package:pregai/services/auth_api.dart';

void main() {
  testWidgets('Admin can sign in, but is absent from public signup roles', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    expect(find.text('Admin sign in'), findsOneWidget);
    await tester.tap(find.text('Sign Up'));
    await tester.pumpAndSettle();
    expect(find.text('Admin'), findsNothing);
  });

  final roles = <({UserRole role, String label, String apiValue})>[
    (role: UserRole.patient, label: 'Patient', apiValue: 'patient'),
    (role: UserRole.doctor, label: 'Doctor', apiValue: 'doctor'),
    (role: UserRole.ashaWorker, label: 'ASHA Worker', apiValue: 'asha_worker'),
  ];

  for (final entry in roles) {
    testWidgets(
        '${entry.label} signup keeps its role in OTP and registration requests',
        (tester) async {
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        final data = request.url.path.endsWith('/register')
            ? {
                'message': 'Account created successfully',
                'email': 'test@example.com'
              }
            : {
                'message': 'Verification code sent.',
                'resend_after_seconds': 60
              };
        return http.Response(
          jsonEncode({'status': 'success', 'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      AuthApi.clientOverride = client;
      try {
        await tester.pumpWidget(
          const MaterialApp(home: RoleSelectionScreen(forSignUp: true)),
        );
        await tester.tap(find.text(entry.label));
        await tester.pumpAndSettle();

        final formFields = find.byType(TextFormField);
        await tester.enterText(formFields.at(0), 'Test Person');
        await tester.enterText(formFields.at(1), 'test@example.com');
        await tester.enterText(formFields.at(2), 'secure-password');
        await tester.enterText(formFields.at(3), 'secure-password');
        await tester.tap(find.text('Send Email Code'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(requests.length == 1, true);
        expect(find.byType(TextFormField).evaluate().length, 5);
        expect(requests[0].url.path.endsWith('/auth/otp'), true);
        expect(jsonDecode(requests[0].body)['role'] == entry.apiValue, true);

        await tester.enterText(find.byType(TextFormField).at(4), '123456');
        final verifyButton = find.text('Verify OTP & Create Account');
        await tester.ensureVisible(verifyButton);
        await tester.pumpAndSettle();
        await tester.tap(verifyButton);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(requests.length == 2, true);
        expect(requests[1].url.path.endsWith('/auth/register'), true);
        expect(jsonDecode(requests[1].body)['role'] == entry.apiValue, true);
      } finally {
        AuthApi.clientOverride = null;
        client.close();
      }
    });
  }

  testWidgets('OTP field is hidden when the OTP request fails', (tester) async {
    final client = MockClient((request) async => http.Response(
          jsonEncode({
            'status': 'error',
            'message': 'Email delivery failed. Please try again later.'
          }),
          503,
          headers: {'content-type': 'application/json'},
        ));
    AuthApi.clientOverride = client;
    try {
      await tester.pumpWidget(const MaterialApp(
          home: SignUpScreen(initialRole: UserRole.ashaWorker)));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Test Person');
      await tester.enterText(fields.at(1), 'test@example.com');
      await tester.enterText(fields.at(2), 'secure-password');
      await tester.enterText(fields.at(3), 'secure-password');
      await tester.tap(find.text('Send Email Code'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(TextFormField).evaluate().length, 4);
      expect(find.text('Email delivery failed. Please try again later.'),
          findsOneWidget);
    } finally {
      AuthApi.clientOverride = null;
      client.close();
    }
  });
}
