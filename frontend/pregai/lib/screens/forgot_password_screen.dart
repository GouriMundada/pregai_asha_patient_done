import 'package:flutter/material.dart';
import '../localization/app_language.dart';

import '../models/user_role.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import 'reset_password_screen.dart';

class ForgotPasswordScreen extends StatefulWidget {
  final UserRole role;
  const ForgotPasswordScreen({super.key, required this.role});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _busy = false;
  bool _requested = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _requestReset() async {
    if (!_formKey.currentState!.validate() || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AuthApi.requestPasswordReset(_email.text);
      if (mounted) setState(() => _requested = true);
    } on AuthApiException catch (e) {
      if (mounted) {
        setState(() => _error = AppLanguage.instance.translate(e.message));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(AppLanguage.instance.translate('Forgot Password'))),
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.softPinkGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppMetrics.spaceL),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.lock_reset_rounded,
                        color: AppColors.primary, size: 64),
                    const SizedBox(height: AppMetrics.spaceL),
                    Text(
                        '${AppLanguage.instance.translate(widget.role.label)}: ${AppLanguage.instance.translate('Reset your account password')}',
                        style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: AppMetrics.spaceS),
                    Text(
                      AppLanguage.instance.translate(_requested
                          ? 'If an account exists for this email, password-reset instructions will be sent. Check your inbox for the one-time token.'
                          : 'Enter the email address associated with your account. We will send reset instructions if an account exists.'),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: AppMetrics.spaceL),
                    AppTextField(
                      label: AppLanguage.instance.translate("Email"),
                      icon: Icons.email_outlined,
                      isRequired: true,
                      keyboardType: TextInputType.emailAddress,
                      readOnly: _requested,
                      controller: _email,
                      validator: (value) {
                        final email = value?.trim() ?? '';
                        return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(email)
                            ? null
                            : 'Enter a valid email address';
                      },
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: AppMetrics.spaceS),
                      Text(_error!,
                          style: const TextStyle(color: AppColors.danger)),
                    ],
                    if (!_requested)
                      AppButton(
                        label: AppLanguage.instance
                            .translate("Send Reset Instructions"),
                        icon: Icons.email_outlined,
                        isLoading: _busy,
                        onPressed: _requestReset,
                      )
                    else ...[
                      AppButton(
                        label:
                            AppLanguage.instance.translate("Enter Reset Token"),
                        icon: Icons.key_rounded,
                        onPressed: () =>
                            Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) =>
                              ResetPasswordScreen(role: widget.role),
                        )),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _requested = false;
                                  _error = null;
                                }),
                        child: Text(AppLanguage.instance
                            .translate('Request another email')),
                      ),
                    ],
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
