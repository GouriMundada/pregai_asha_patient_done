// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:pregai/main.dart';
import 'package:pregai/models/user_role.dart';
import 'package:pregai/screens/role_login_screen.dart';

void main() {
  testWidgets('PregAI app starts on its splash screen',
      (WidgetTester tester) async {
    await tester.pumpWidget(const PregAIApp());
    expect(find.text('PregAI'), findsOneWidget);
    expect(find.text('Maternal Care Assistant'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2400));
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('Role login pre-fills the username and hides the password',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: RoleLoginScreen(
          role: UserRole.ashaWorker,
          initialUsername: 'new-worker',
        ),
      ),
    );

    final fields =
        tester.widgetList<TextFormField>(find.byType(TextFormField)).toList();
    expect(fields, hasLength(2));
    expect(fields.first.controller?.text, 'new-worker');
    final editableFields =
        tester.widgetList<EditableText>(find.byType(EditableText)).toList();
    expect(editableFields.last.obscureText, isTrue);
  });
}
