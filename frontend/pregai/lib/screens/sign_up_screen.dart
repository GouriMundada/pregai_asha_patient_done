import 'dart:async';

import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../models/user_role.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import 'role_login_screen.dart';

class SignUpScreen extends StatefulWidget {
  final UserRole initialRole;
  const SignUpScreen({super.key, required this.initialRole});
  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _otp = TextEditingController();
  bool _sending = false;
  bool _otpSent = false;
  bool _created = false;
  int _resendSecondsLeft = 0;
  Timer? _cooldownTimer;
  String? _error;
  UserRole get _role => widget.initialRole;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    _otp.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    setState(() => _resendSecondsLeft = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSecondsLeft <= 1) {
        timer.cancel();
        setState(() => _resendSecondsLeft = 0);
      } else {
        setState(() => _resendSecondsLeft--);
      }
    });
  }

  Future<void> _sendOtp({bool resend = false}) async {
    if (!resend && !_formKey.currentState!.validate()) return;
    if (resend && _resendSecondsLeft > 0) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final cooldown = await AuthApi.sendOtp(_email.text.trim(), _role);
      if (mounted) {
        setState(() {
          _otpSent = true;
          _otp.clear();
        });
        _startCooldown(cooldown);
      }
    } on AuthApiException catch (e) {
      if (mounted) {
        setState(() => _error = AppLanguage.instance.translate(e.message));
        if (resend && e.retryAfterSeconds != null) {
          _startCooldown(e.retryAfterSeconds!);
        }
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _register() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_otpSent) {
      await _sendOtp();
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await AuthApi.register(
          name: _name.text.trim(),
          email: _email.text.trim(),
          password: _password.text,
          otp: _otp.text.trim(),
          role: _role);
      if (mounted) setState(() => _created = true);
    } on AuthApiException catch (e) {
      if (mounted) {
        setState(() => _error = AppLanguage.instance.translate(e.message));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(AppLanguage.instance
              .translate(_created ? 'Account created' : 'Create Account'))),
      body: SafeArea(
          child: Center(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppMetrics.spaceL),
                  child: _created
                      ? Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.check_circle_outline,
                              color: AppColors.primary, size: 72),
                          const SizedBox(height: AppMetrics.spaceM),
                          Text(
                              AppLanguage.instance
                                  .translate('Account created successfully'),
                              style: Theme.of(context).textTheme.headlineSmall,
                              textAlign: TextAlign.center),
                          const SizedBox(height: AppMetrics.spaceL),
                          AppButton(
                              label: AppLanguage.instance
                                  .translate("Continue to Login"),
                              icon: Icons.login_rounded,
                              onPressed: () => Navigator.of(context)
                                  .pushAndRemoveUntil(
                                      MaterialPageRoute(
                                          builder: (_) =>
                                              RoleLoginScreen(role: _role)),
                                      (route) => false)),
                        ])
                      : Form(
                          key: _formKey,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                    AppLanguage.instance
                                        .translate('Create Account'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineMedium),
                                const SizedBox(height: 8),
                                Text(
                                    '${AppLanguage.instance.translate(_role.label)} • ${AppLanguage.instance.translate('Create your account with email verification.')}',
                                    style:
                                        Theme.of(context).textTheme.bodyMedium),
                                const SizedBox(height: AppMetrics.spaceL),
                                AppTextField(
                                    label: AppLanguage.instance
                                        .translate("Full Name"),
                                    icon: Icons.badge_outlined,
                                    isRequired: true,
                                    readOnly: _otpSent,
                                    controller: _name,
                                    validator: (v) =>
                                        (v?.trim().isEmpty ?? true)
                                            ? 'Full name is required'
                                            : null),
                                AppTextField(
                                    label:
                                        AppLanguage.instance.translate("Email"),
                                    icon: Icons.email_outlined,
                                    isRequired: true,
                                    readOnly: _otpSent,
                                    keyboardType: TextInputType.emailAddress,
                                    controller: _email,
                                    validator: (v) {
                                      final email = v?.trim() ?? '';
                                      return RegExp(
                                                  r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                              .hasMatch(email)
                                          ? null
                                          : 'Enter a valid email address';
                                    }),
                                AppTextField(
                                    label: AppLanguage.instance
                                        .translate("Password"),
                                    icon: Icons.lock_outline,
                                    isRequired: true,
                                    readOnly: _otpSent,
                                    obscureText: true,
                                    controller: _password,
                                    validator: (v) => (v?.length ?? 0) < 8
                                        ? 'Use at least 8 characters'
                                        : null),
                                AppTextField(
                                    label: AppLanguage.instance
                                        .translate("Confirm Password"),
                                    icon: Icons.lock_outline,
                                    isRequired: true,
                                    readOnly: _otpSent,
                                    obscureText: true,
                                    controller: _confirm,
                                    validator: (v) => v != _password.text
                                        ? 'Passwords do not match'
                                        : null),
                                if (_otpSent)
                                  Padding(
                                      padding: const EdgeInsets.only(
                                          bottom: AppMetrics.spaceM),
                                      child: Text(
                                          '${AppLanguage.instance.translate('Enter the code sent to')} ${_email.text.trim()}. ${AppLanguage.instance.translate('It expires after 10 minutes.')}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium)),
                                if (_otpSent)
                                  AppTextField(
                                      label: AppLanguage.instance
                                          .translate("Email verification code"),
                                      icon: Icons.verified_user_outlined,
                                      isRequired: true,
                                      keyboardType: TextInputType.number,
                                      controller: _otp,
                                      validator: (v) => (v?.trim().length ??
                                                  0) !=
                                              6
                                          ? 'Enter the 6-digit code sent to your email'
                                          : null),
                                if (_error != null)
                                  Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 12),
                                      child: Text(_error!,
                                          style: const TextStyle(
                                              color: AppColors.danger))),
                                AppButton(
                                    label: _otpSent
                                        ? 'Verify OTP & Create Account'
                                        : 'Send Email Code',
                                    icon: _otpSent
                                        ? Icons.person_add_alt_1
                                        : Icons.email_outlined,
                                    isLoading: _sending,
                                    onPressed: _register),
                                if (_otpSent)
                                  TextButton(
                                      onPressed:
                                          _sending || _resendSecondsLeft > 0
                                              ? null
                                              : () => _sendOtp(resend: true),
                                      child: Text(_resendSecondsLeft > 0
                                          ? 'Resend code in ${_resendSecondsLeft}s'
                                          : 'Resend code')),
                              ]))))),
    );
  }
}
