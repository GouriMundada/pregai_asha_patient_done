import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pregai/localization/app_language.dart';
import 'package:pregai/screens/patient_dashboard_screen.dart';
import 'package:pregai/screens/settings_screen.dart';
import 'package:pregai/services/auth_api.dart';
import 'package:pregai/session/user_session.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLanguage.instance.setLanguage('Hindi');
    UserSession.currentRole = UserRole.patient;
    UserSession.currentUserId = 'patient-user-1';
    UserSession.currentUserName = 'Asha';
    UserSession.currentUserEmail = 'asha@example.com';
    UserSession.currentPatientId = 'patient-1';
    UserSession.accessToken = 'test-token';
    AuthApi.clientOverride = MockClient((request) async => http.Response(
          jsonEncode({
            'data': {
              'id': 'patient-1',
              'name': 'Asha',
              'age': 28,
              'phone': '9876543210',
              'address': 'Village Road',
              'preferred_language': 'Hindi',
              'pregnancies': [
                {
                  'lmp': '2026-01-01',
                  'gestational_age_weeks': 32,
                  'edd': '2026-10-08',
                  'pregnancy_type': 'Singleton',
                }
              ],
              'anc_visits': [],
              'risk_assessments': [],
            }
          }),
          200,
        ));
  });

  tearDown(() {
    AuthApi.clientOverride = null;
    UserSession.currentRole = null;
    UserSession.accessToken = null;
  });

  testWidgets('patient dashboard and settings follow Hindi and English',
      (tester) async {
    await tester.pumpWidget(AppLanguageScope(
      notifier: AppLanguage.instance,
      child: MaterialApp(
        initialRoute: '/patient-home',
        routes: {
          '/patient-home': (_) => const PatientDashboardScreen(),
          '/settings': (_) => const SettingsScreen(),
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('मरीज डैशबोर्ड'), findsOneWidget);
    expect(find.text('मेरी प्रोफ़ाइल'), findsOneWidget);
    expect(find.textContaining('नाम:'), findsOneWidget);
    expect(find.textContaining('फ़ोन नंबर:'), findsOneWidget);
    expect(find.textContaining('आयु: 28'), findsOneWidget);
    expect(find.textContaining('पता: Village Road'), findsOneWidget);
    expect(find.textContaining('पसंदीदा भाषा: हिन्दी'), findsOneWidget);
    expect(find.text('गर्भावस्था की जानकारी'), findsOneWidget);
    expect(find.textContaining('अंतिम मासिक धर्म:'), findsOneWidget);
    expect(
        find.textContaining('गर्भावस्था की अवधि: 32 सप्ताह'), findsOneWidget);
    expect(find.textContaining('प्रसव की अनुमानित तारीख: 2026-10-08'),
        findsOneWidget);
    expect(find.textContaining('गर्भावस्था का प्रकार:'), findsOneWidget);
    expect(find.text(AppLanguage.instance.translate('My Health Records')),
        findsOneWidget);
    expect(
        find.text(AppLanguage.instance
            .translate('No health records have been saved yet.')),
        findsOneWidget);
    expect(find.text('Latest ANC Visit'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, -1600));
    await tester.pumpAndSettle();
    expect(find.text('जोखिम मूल्यांकन'), findsOneWidget);
    expect(find.text('No saved risk assessment is available.'), findsOneWidget);

    await tester.tap(find.text('सेटिंग्स'));
    await tester.pumpAndSettle();
    expect(find.text('सेटिंग्स'), findsNWidgets(2));

    await tester.drag(find.byType(ListView).last, const Offset(0, -700));
    await tester.pumpAndSettle();
    final languageTile = find.text(AppLanguage.instance.translate('Language'));
    await tester.ensureVisible(languageTile);
    await tester.drag(find.byType(ListView).last, const Offset(0, 120));
    await tester.pumpAndSettle();
    await tester.tap(languageTile);
    await tester.pumpAndSettle();
    final englishOption = find.text('English');
    await tester.ensureVisible(englishOption);
    await tester.tap(englishOption);
    await tester.pumpAndSettle();
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('pregai_language'), 'English');
    await AppLanguage.instance.loadLanguage();
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsNWidgets(2));

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Patient Dashboard'), findsOneWidget);
    expect(find.text('My Profile'), findsOneWidget);
    expect(find.text('Pregnancy Information'), findsOneWidget);
    expect(find.text('My Health Records'), findsOneWidget);
    expect(find.text('Latest ANC Visit'), findsNothing);
    final riskAssessment = find.text('Risk Assessment');
    await tester.scrollUntilVisible(riskAssessment, 250,
        scrollable: find.byType(Scrollable).first);
    expect(riskAssessment, findsOneWidget);
  });
}
