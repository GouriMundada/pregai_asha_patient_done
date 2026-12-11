import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pregai/localization/app_language.dart';
import 'package:pregai/screens/settings_screen.dart';
import 'package:pregai/session/user_session.dart';
import 'package:pregai/utils/validators.dart';

void main() {
  testWidgets(
      'language changes rebuild dependent widgets and catalog keys exist',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('English');
    await tester.pumpWidget(AppLanguageScope(
      notifier: AppLanguage.instance,
      child: MaterialApp(
        home: Builder(builder: (context) {
          AppLanguageScope.maybeOf(context);
          return Scaffold(
              body: Text(AppLanguage.instance.translate('Settings')));
        }),
      ),
    ));
    expect(find.text('Settings'), findsOneWidget);
    await AppLanguage.instance.setLanguage('Hindi');
    await tester.pump();
    expect(find.text('सेटिंग्स'), findsOneWidget);
    for (final key in AppLanguage.instance.localizedKeys) {
      expect(AppLanguage.instance.translate(key).isNotEmpty, isTrue,
          reason: 'Missing Hindi translation for $key');
    }
    expect(Validators.requiredText('Name', ''), 'नाम आवश्यक है');
    await AppLanguage.instance.setLanguage('English');
  });

  testWidgets('settings shows sync only for patient and ASHA roles',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('English');
    for (final role in UserRole.values) {
      UserSession.currentRole = role;
      UserSession.currentUserId = '93eb6f89-fe77-4524-bff0-67af24e4e812';
      UserSession.currentUserName = 'Priya Sharma';
      UserSession.currentUserEmail = 'priya@example.com';

      await tester.pumpWidget(
        MaterialApp(home: SettingsScreen(key: ValueKey(role))),
      );
      expect(find.text('Priya Sharma'), findsOneWidget);
      expect(find.text(AppLanguage.instance.translate(role.label)),
          findsOneWidget);
      expect(find.text(UserSession.currentUserId), findsNothing);
      if (role == UserRole.patient || role == UserRole.ashaWorker) {
        final syncTile = find.text('Data Synchronization');
        await tester.scrollUntilVisible(syncTile, 250,
            scrollable: find.byType(Scrollable).first);
        expect(syncTile, findsOneWidget,
            reason: 'sync should be available for ${role.label}');
      } else {
        expect(find.text('Data Synchronization'), findsNothing,
            reason: 'sync should not be available for ${role.label}');
      }
    }
  });

  testWidgets('settings uses email instead of an identifier when name is UUID',
      (tester) async {
    UserSession.currentRole = UserRole.doctor;
    UserSession.currentUserId = '93eb6f89-fe77-4524-bff0-67af24e4e812';
    UserSession.currentUserName = UserSession.currentUserId;
    UserSession.currentUserEmail = 'doctor@example.com';

    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    expect(find.text('doctor@example.com'), findsOneWidget);
    expect(find.text(UserSession.currentUserId), findsNothing);
  });

  testWidgets('language chooser renders हिन्दी and persists Hindi selection',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('English');

    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.tap(find.text('Language'));
    await tester.pumpAndSettle();

    expect(find.text('English'), findsNWidgets(2));
    expect(find.text('हिन्दी'), findsOneWidget);

    await tester.tap(find.text('हिन्दी'));
    await tester.pumpAndSettle();

    expect(AppLanguage.instance.language, 'Hindi');
    expect(AppLanguage.instance.translate('Hindi'), 'हिन्दी');
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('pregai_language'), 'Hindi');
  });
}
