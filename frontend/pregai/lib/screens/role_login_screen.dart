import 'dart:async';

import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../services/auth_api.dart';
import '../session/user_session.dart';
import '../services/sync_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import 'forgot_password_screen.dart';

class RoleLoginScreen extends StatefulWidget {
  final UserRole role;
  final String? initialUsername;
  const RoleLoginScreen({super.key, required this.role, this.initialUsername});
  @override
  State<RoleLoginScreen> createState() => _RoleLoginScreenState();
}

class _RoleLoginScreenState extends State<RoleLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _email.text = widget.initialUsername ?? '';
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await AuthApi.login(
          email: _email.text.trim(),
          password: _password.text,
          selectedRole: widget.role);
      if (!mounted) return;
      UserSession.currentRole = user.role;
      UserSession.currentUserId = user.id;
      UserSession.currentUserName = user.name;
      UserSession.currentUserEmail = user.email;
      UserSession.currentPatientId = user.patientId;
      UserSession.accessToken = user.token;
      await UserSession.persist();
      if (!mounted) return;
      if (user.role != UserRole.doctor && user.role != UserRole.admin) {
        unawaited(SyncService.syncPending());
      }
      final route = switch (user.role) {
        UserRole.ashaWorker => '/home',
        UserRole.doctor => '/doctor-home',
        UserRole.patient => '/patient-home',
        UserRole.admin => '/admin-home',
      };
      Navigator.of(context).pushNamedAndRemoveUntil(route, (route) => false);
    } on AuthApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = AppLanguage.instance.translate(e.message);
        });
      }
    } on Exception {
      UserSession.logout();
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Secure session storage is unavailable. Please try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(
              '${AppLanguage.instance.translate(widget.role.label)} ${AppLanguage.instance.translate('Login')}')),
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
                                Icon(
                                    switch (widget.role) {
                                      UserRole.patient =>
                                        Icons.pregnant_woman_rounded,
                                      UserRole.doctor =>
                                        Icons.medical_services_rounded,
                                      UserRole.ashaWorker =>
                                          Icons.volunteer_activism_rounded,
                                      UserRole.admin =>
                                          Icons.admin_panel_settings_outlined,
                                    },
                                    size: 64,
                                    color: AppColors.primary),
                                const SizedBox(height: AppMetrics.spaceL),
                                AppTextField(
                                    label:
                                        AppLanguage.instance.translate("Email"),
                                    icon: Icons.email_outlined,
                                    isRequired: true,
                                    keyboardType: TextInputType.emailAddress,
                                    controller: _email,
                                    validator: (v) =>
                                        (v?.contains('@') ?? false)
                                            ? null
                                            : 'Enter a valid email address'),
                                TextFormField(
                                    controller: _password,
                                    obscureText: _obscure,
                                    validator: (v) => (v?.isNotEmpty ?? false)
                                        ? null
                                        : 'Password is required',
                                    decoration: InputDecoration(
                                        labelText: 'Password *',
                                        prefixIcon: const Icon(
                                            Icons.lock_outline,
                                            color: AppColors.primary),
                                        suffixIcon: IconButton(
                                            icon: Icon(_obscure
                                                ? Icons.visibility_outlined
                                                : Icons
                                                    .visibility_off_outlined),
                                            onPressed: () => setState(
                                                () => _obscure = !_obscure)))),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: () => Navigator.of(context).push(
                                        MaterialPageRoute(
                                            builder: (_) =>
                                                ForgotPasswordScreen(
                                                    role: widget.role))),
                                    child: Text(AppLanguage.instance
                                        .translate('Forgot Password?')),
                                  ),
                                ),
                                if (_error != null)
                                  Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: Text(_error!,
                                          style: const TextStyle(
                                              color: AppColors.danger))),
                                const SizedBox(height: AppMetrics.spaceM),
                                AppButton(
                                    label:
                                        AppLanguage.instance.translate("Login"),
                                    icon: Icons.login_rounded,
                                    isLoading: _busy,
                                    onPressed: _login),
                                const SizedBox(height: AppMetrics.spaceS),
                                AppButton(
                                    label:
                                        AppLanguage.instance.translate("Back"),
                                    icon: Icons.arrow_back_rounded,
                                    type: AppButtonType.secondary,
                                    onPressed: () =>
                                        Navigator.of(context).pop()),
                              ])))))),
    );
  }
}
