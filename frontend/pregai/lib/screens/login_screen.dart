import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../theme/app_theme.dart';
import '../session/user_session.dart';
import '../widgets/app_button.dart';
import 'role_selection_screen.dart';
import 'role_login_screen.dart';

/// Welcome screen offering account creation and login for an existing account.
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.veryLightPink, AppColors.white],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppMetrics.spaceXL),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: const BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.favorite_rounded,
                      color: AppColors.white,
                      size: 44,
                    ),
                  ),
                  const SizedBox(height: AppMetrics.spaceL),
                  Text(
                    AppLanguage.instance.translate('Welcome to PregAI Rural'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: AppColors.darkText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    AppLanguage.instance.translate(
                        'Maternal Care Assistant for ASHA / Health Workers'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 15, color: AppColors.greyText),
                  ),
                  const SizedBox(height: AppMetrics.spaceXL),
                  AppButton(
                    label: AppLanguage.instance.translate("Sign Up"),
                    icon: Icons.person_add_alt_1_rounded,
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              const RoleSelectionScreen(forSignUp: true),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: AppMetrics.spaceS),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const RoleLoginScreen(role: UserRole.admin),
                      ),
                    ),
                    child: const Text('Admin sign in'),
                  ),
                  const SizedBox(height: AppMetrics.spaceM),
                  AppButton(
                    label: AppLanguage.instance.translate("Login"),
                    icon: Icons.arrow_forward_rounded,
                    type: AppButtonType.secondary,
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                            builder: (_) => const RoleSelectionScreen()),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
