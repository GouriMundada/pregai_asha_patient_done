import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pregai/models/user_role.dart';
import 'package:pregai/screens/forgot_password_screen.dart';
import 'package:pregai/screens/role_login_screen.dart';
import 'package:pregai/screens/reset_password_screen.dart';
import 'package:pregai/services/auth_api.dart';

void main() {
  tearDown(() => AuthApi.clientOverride = null);

  for (final role in UserRole.values) {
    testWidgets('${role.label} login opens Forgot Password', (tester) async {
      await tester.pumpWidget(MaterialApp(home: RoleLoginScreen(role: role)));
      expect(find.text('Forgot Password?'), findsOneWidget);
      await tester.tap(find.text('Forgot Password?'));
      await tester.pumpAndSettle();
      expect(find.text('Forgot Password'), findsOneWidget);
    });
  }

  testWidgets('forgot password shows generic response and sends only email',
      (tester) async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode({
          'status': 'success',
          'data': {
            'message':
                'If an account exists for this email, password-reset instructions will be sent.'
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    AuthApi.clientOverride = client;

    await tester.pumpWidget(
        const MaterialApp(home: ForgotPasswordScreen(role: UserRole.patient)));
    await tester.enterText(
        find.byType(TextFormField).first, 'person@example.com');
    await tester.tap(find.text('Send Reset Instructions'));
    await tester.pumpAndSettle();

    expect(captured?.url.path.endsWith('/auth/password-reset/request'), isTrue);
    expect(jsonDecode(captured!.body), {'email': 'person@example.com'});
    expect(find.textContaining('If an account exists for this email'),
        findsOneWidget);
    expect(find.text('Enter Reset Token'), findsOneWidget);
    client.close();
  });

  testWidgets('reset password blocks mismatches before submitting',
      (tester) async {
    var requestCount = 0;
    final client = MockClient((request) async {
      requestCount++;
      return http.Response('{}', 200);
    });
    AuthApi.clientOverride = client;

    await tester.pumpWidget(
        const MaterialApp(home: ResetPasswordScreen(role: UserRole.doctor)));
    final fields = find.byType(TextFormField);
    await tester.enterText(
        fields.at(0), 'a-valid-reset-token-value-1234567890');
    await tester.enterText(fields.at(1), 'new-secure-pass-123');
    await tester.enterText(fields.at(2), 'does-not-match');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Reset Password'));
    await tester.pumpAndSettle();

    expect(requestCount, 0);
    expect(find.text('Passwords do not match'), findsOneWidget);
    client.close();
  });

  testWidgets('successful reset posts new credentials then offers login',
      (tester) async {
    http.Request? captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(
        jsonEncode({
          'status': 'success',
          'data': {'message': 'Password reset successfully.'}
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    AuthApi.clientOverride = client;

    await tester.pumpWidget(const MaterialApp(
        home: ResetPasswordScreen(role: UserRole.ashaWorker)));
    final fields = find.byType(TextFormField);
    await tester.enterText(
        fields.at(0), 'a-valid-reset-token-value-1234567890');
    await tester.enterText(fields.at(1), 'new-secure-pass-123');
    await tester.enterText(fields.at(2), 'new-secure-pass-123');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Reset Password'));
    await tester.pumpAndSettle();

    expect(captured?.url.path.endsWith('/auth/password-reset/confirm'), isTrue);
    expect(jsonDecode(captured!.body), {
      'token': 'a-valid-reset-token-value-1234567890',
      'new_password': 'new-secure-pass-123',
      'confirm_password': 'new-secure-pass-123',
    });
    expect(find.text('Password reset successfully.'), findsOneWidget);
    expect(find.text('Return to ASHA Worker Login'), findsOneWidget);
    client.close();
  });
}
