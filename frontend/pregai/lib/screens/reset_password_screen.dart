import 'package:flutter/material.dart';
import '../localization/app_language.dart';

import '../models/user_role.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import 'role_login_screen.dart';

class ResetPasswordScreen extends StatefulWidget {
  final UserRole role;
  const ResetPasswordScreen({super.key, required this.role});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _token = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  bool _complete = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _resetPassword() async {
    if (!_formKey.currentState!.validate() || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthApi.confirmPasswordReset(
        token: _token.text,
        newPassword: _password.text,
        confirmPassword: _confirmation.text,
      );
      if (mounted) setState(() => _complete = true);
    } on AuthApiException catch (e) {
      if (mounted) {
        setState(() => _error = AppLanguage.instance.translate(e.message));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _returnToLogin() {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => RoleLoginScreen(role: widget.role)),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar:
          AppBar(title: Text(AppLanguage.instance.translate('Reset Password'))),
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.softPinkGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppMetrics.spaceL),
              child: _complete
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(Icons.check_circle_outline,
                            color: AppColors.primary, size: 68),
                        const SizedBox(height: AppMetrics.spaceM),
                        Text(
                            AppLanguage.instance
                                .translate('Password reset successfully.'),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall),
                        const SizedBox(height: AppMetrics.spaceL),
                        AppButton(
                            label:
                                '${AppLanguage.instance.translate('Return to')} ${AppLanguage.instance.translate(widget.role.label)} ${AppLanguage.instance.translate('Login')}',
                            icon: Icons.login_rounded,
                            onPressed: _returnToLogin),
                      ],
                    )
                  : Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                              AppLanguage.instance
                                  .translate('Choose a new password'),
                              style:
                                  Theme.of(context).textTheme.headlineMedium),
                          const SizedBox(height: AppMetrics.spaceS),
                          Text(
                              AppLanguage.instance.translate(
                                  'Copy the one-time token from your email. It expires after 15 minutes.'),
                              style: Theme.of(context).textTheme.bodyMedium),
                          const SizedBox(height: AppMetrics.spaceL),
                          AppTextField(
                            label: AppLanguage.instance
                                .translate("Password reset token"),
                            icon: Icons.key_rounded,
                            isRequired: true,
                            obscureText: _obscure,
                            controller: _token,
                            validator: (value) =>
                                (value?.trim().length ?? 0) < 32
                                    ? 'Enter the reset token from your email'
                                    : null,
                          ),
                          AppTextField(
                            label:
                                AppLanguage.instance.translate("New Password"),
                            icon: Icons.lock_outline,
                            isRequired: true,
                            obscureText: _obscure,
                            controller: _password,
                            validator: (value) => (value?.length ?? 0) < 8
                                ? 'Use at least 8 characters'
                                : null,
                          ),
                          AppTextField(
                            label: AppLanguage.instance
                                .translate("Confirm New Password"),
                            icon: Icons.lock_outline,
                            isRequired: true,
                            obscureText: _obscure,
                            controller: _confirmation,
                            validator: (value) => value != _password.text
                                ? 'Passwords do not match'
                                : null,
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                              icon: Icon(_obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined),
                              label: Text(_obscure
                                  ? 'Show passwords'
                                  : 'Hide passwords'),
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: AppMetrics.spaceS),
                            Text(_error!,
                                style:
                                    const TextStyle(color: AppColors.danger)),
                          ],
                          AppButton(
                              label: AppLanguage.instance
                                  .translate("Reset Password"),
                              icon: Icons.lock_reset_rounded,
                              isLoading: _busy,
                              onPressed: _resetPassword),
                        ],
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
