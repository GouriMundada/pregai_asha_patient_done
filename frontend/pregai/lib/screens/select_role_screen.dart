import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../models/user_role.dart';
import '../theme/app_theme.dart';
import '../widgets/mode_selection_card.dart';
import 'role_login_screen.dart';

/// Shown right after Splash, before Login. The chosen role is passed
/// into LoginScreen, which then only shows credential fields for that
/// role (see login_screen.dart).
class SelectRoleScreen extends StatelessWidget {
  const SelectRoleScreen({super.key});

  void _openLogin(BuildContext context, UserRole role) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => RoleLoginScreen(role: role)),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.softPinkGradient),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppMetrics.spaceL),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppMetrics.spaceL),
                Center(
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: const BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.favorite_rounded,
                        color: Colors.white, size: 34),
                  ),
                ),
                const SizedBox(height: AppMetrics.spaceL),
                Text(
                  AppLanguage.instance.translate('PregAI Rural'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  AppLanguage.instance.translate('Select User Mode'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  AppLanguage.instance
                      .translate('Choose how you\'d like to continue'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppMetrics.spaceXL),
                ModeSelectionCard(
                  icon: Icons.volunteer_activism_rounded,
                  title: AppLanguage.instance.translate("ASHA / HEALTH WORKER"),
                  description:
                      'Register patients, perform ANC assessments and monitor maternal health.',
                  selected: false,
                  onTap: () => _openLogin(context, UserRole.ashaWorker),
                ),
                const SizedBox(height: AppMetrics.spaceM),
                ModeSelectionCard(
                  icon: Icons.medical_services_rounded,
                  title: AppLanguage.instance.translate("DOCTOR"),
                  description:
                      'Review patient records, risk assessments and AI-generated reports.',
                  selected: false,
                  onTap: () => _openLogin(context, UserRole.doctor),
                ),
                const SizedBox(height: AppMetrics.spaceM),
                ModeSelectionCard(
                  icon: Icons.pregnant_woman_rounded,
                  title: AppLanguage.instance.translate("PATIENT"),
                  description:
                      'View your health record, risk status and maternal care guidance.',
                  selected: false,
                  onTap: () => _openLogin(context, UserRole.patient),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
