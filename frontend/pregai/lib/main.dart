import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'theme/app_theme.dart';
import 'session/user_session.dart';
import 'widgets/role_gate.dart';
import 'screens/splash_screen.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'screens/doctor_dashboard_screen.dart';
import 'screens/patient_dashboard_screen.dart';
import 'screens/admin_dashboard_screen.dart';
import 'screens/patient_records_screen.dart';
import 'screens/risk_assessment_screen.dart';
import 'screens/settings_screen.dart';
import 'services/sync_service.dart';
import 'localization/app_language.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await UserSession.restore();
  await AppLanguage.instance.loadLanguage();

  runApp(const PregAIApp());
}

class PregAIApp extends StatefulWidget {
  const PregAIApp({super.key});

  @override
  State<PregAIApp> createState() => _PregAIAppState();
}

class _PregAIAppState extends State<PregAIApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SyncService.startWatchingConnectivity();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(SyncService.stopWatchingConnectivity());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        UserSession.accessToken != null &&
        !UserSession.isAdmin) {
      unawaited(_syncOnResume());
    }
  }

  Future<void> _syncOnResume() async {
    if (await SyncService.checkServer()) {
      await SyncService.syncPending();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppLanguageScope(
      notifier: AppLanguage.instance,
      child: AnimatedBuilder(
        animation: AppLanguage.instance,
        builder: (context, child) {
          return MaterialApp(
            title: 'PregAI',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            locale: AppLanguage.instance.locale,
            supportedLocales: const [Locale('en'), Locale('hi')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            initialRoute: '/',
            routes: {
              '/': (context) => const SplashScreen(),
              '/login': (context) => const LoginScreen(),
              '/home': (context) => const RoleGate(
                    allowedRoles: [UserRole.ashaWorker],
                    child: HomeScreen(),
                  ),
              '/doctor-home': (context) => const RoleGate(
                    allowedRoles: [UserRole.doctor],
                    child: DoctorDashboardScreen(),
                  ),
              '/patient-home': (context) => const RoleGate(
                    allowedRoles: [UserRole.patient],
                    child: PatientDashboardScreen(),
                  ),
              '/admin-home': (context) => const RoleGate(
                    allowedRoles: [UserRole.admin],
                    child: AdminDashboardScreen(),
                  ),
              '/patient-records': (context) => const RoleGate(
                    allowedRoles: [
                      UserRole.ashaWorker,
                      UserRole.doctor,
                    ],
                    child: PatientRecordsScreen(),
                  ),
              '/risk-assessment': (context) => const RoleGate(
                    allowedRoles: [
                      UserRole.ashaWorker,
                      UserRole.doctor,
                    ],
                    child: RiskAssessmentScreen(),
                  ),
              '/settings': (context) => const RoleGate(
                    allowedRoles: [
                      UserRole.ashaWorker,
                      UserRole.doctor,
                      UserRole.patient,
                    ],
                    child: SettingsScreen(),
                  ),
            },
          );
        },
      ),
    );
  }
}
