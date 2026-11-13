import 'package:flutter/material.dart';

import '../localization/app_language.dart';
import '../services/auth_api.dart';
import '../session/user_session.dart';
import '../theme/app_theme.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController(text: UserSession.displayName);
  final _phone = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _canEditPhone = false;
  String? _email;
  String? _address;

  String _t(String value) => AppLanguage.instance.translate(value);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final profile = await AuthApi.getMyProfile();
      if (!mounted) return;
      final name = profile['full_name']?.toString() ?? '';
      _name.text = name.isNotEmpty ? name : UserSession.displayName;
      if (name.isNotEmpty) await UserSession.updateProfileCache(name: name);
      _phone.text = profile['phone']?.toString() ?? '';
      setState(() {
        _email = profile['email']?.toString() ?? UserSession.currentUserEmail;
        _address = profile['address']?.toString();
        _canEditPhone = profile['phone'] is String;
        _loading = false;
      });
    } on AuthApiException catch (error) {
      if (mounted) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLanguage.instance.translate(error.message))));
      }
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final profile = await AuthApi.updateMyProfile(
        fullName: _name.text,
        phone: _canEditPhone ? _phone.text : null,
      );
      final name = profile['full_name']?.toString() ?? _name.text.trim();
      await UserSession.updateProfileCache(name: name);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _email = profile['email']?.toString() ?? _email;
        _phone.text = profile['phone']?.toString() ?? _phone.text;
        _address = profile['address']?.toString() ?? _address;
        _canEditPhone = profile['phone'] is String;
      });
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t('Profile updated successfully.'))));
    } on AuthApiException catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(AppLanguage.instance.translate(error.message))));
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    final role = UserSession.currentRole?.label ?? '';
    return Scaffold(
      appBar: AppBar(title: Text(_t('Profile'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppMetrics.spaceL),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const CircleAvatar(
                        radius: 38,
                        backgroundColor: AppColors.lightPink,
                        child: Icon(Icons.person_outline,
                            color: AppColors.primary, size: 38),
                      ),
                      const SizedBox(height: AppMetrics.spaceM),
                      Center(
                          child: Text(UserSession.displayName,
                              style: Theme.of(context).textTheme.titleLarge)),
                      Center(child: Text(_t(role))),
                      const SizedBox(height: AppMetrics.spaceL),
                      TextFormField(
                        controller: _name,
                        decoration: InputDecoration(labelText: _t('Full Name')),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                                ? _t('Name is required')
                                : null,
                      ),
                      const SizedBox(height: AppMetrics.spaceM),
                      _readOnlyField(
                          _t('Email'), _email ?? UserSession.currentUserEmail),
                      if (UserSession.isPatient && _canEditPhone) ...[
                        const SizedBox(height: AppMetrics.spaceM),
                        TextFormField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(labelText: _t('Phone')),
                        ),
                      ],
                      if (_address != null && _address!.isNotEmpty) ...[
                        const SizedBox(height: AppMetrics.spaceM),
                        _readOnlyField(_t('Address'), _address!),
                      ],
                      const SizedBox(height: AppMetrics.spaceL),
                      FilledButton(
                        onPressed: _saving ? null : _save,
                        child: _saving
                            ? const CircularProgressIndicator()
                            : Text(_t('Save')),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _readOnlyField(String label, String value) => InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: Text(value),
      );
}
