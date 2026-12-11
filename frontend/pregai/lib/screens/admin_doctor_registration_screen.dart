import 'package:flutter/material.dart';

import '../services/auth_api.dart';

class AdminDoctorRegistrationScreen extends StatefulWidget {
  final Map<String, dynamic>? doctor;
  const AdminDoctorRegistrationScreen({super.key, this.doctor});

  @override
  State<AdminDoctorRegistrationScreen> createState() => _AdminDoctorRegistrationScreenState();
}

class _AdminDoctorRegistrationScreenState extends State<AdminDoctorRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fields = {
    'full_name': TextEditingController(),
    'email': TextEditingController(),
    'password': TextEditingController(),
    'phone': TextEditingController(),
    'hospital_or_clinic': TextEditingController(),
    'specialization': TextEditingController(),
    'qualification': TextEditingController(),
    'location': TextEditingController(),
  };
  bool _saving = false;
  String? _error;

  bool get _editing => widget.doctor != null;

  @override
  void initState() {
    super.initState();
    final doctor = widget.doctor;
    if (doctor != null) {
      _fields['full_name']!.text = doctor['full_name']?.toString() ?? '';
      _fields['email']!.text = doctor['email']?.toString() ?? '';
      for (final key in ['phone', 'hospital_or_clinic', 'specialization', 'qualification', 'location']) {
        _fields[key]!.text = doctor[key]?.toString() ?? '';
      }
    }
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final values = {
        for (final entry in _fields.entries)
          if (!_editing || entry.key != 'password') entry.key: entry.value.text.trim(),
      };
      if (_editing) {
        await AuthApi.updateAdminDoctor(widget.doctor!['id'].toString(), values..remove('email'));
      } else {
        await AuthApi.createAdminDoctor(values);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on AuthApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(_editing ? 'Edit Doctor details' : 'Register Doctor')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (!_editing) ...[
                  const Text('The account will remain pending until an Admin approves it.'),
                  const SizedBox(height: 8),
                  const Text('Set an initial password and share it with the Doctor through a secure channel.'),
                ],
                const SizedBox(height: 16),
                _field('full_name', 'Full name', requiredField: true),
                if (!_editing)
                  _field('email', 'Email address', requiredField: true, keyboard: TextInputType.emailAddress)
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextFormField(
                      controller: _fields['email'],
                      readOnly: true,
                      decoration: const InputDecoration(labelText: 'Email address'),
                    ),
                  ),
                if (!_editing)
                  _field('password', 'Initial password (12+ characters)', requiredField: true, secret: true),
                _field('phone', 'Contact number', keyboard: TextInputType.phone),
                _field('hospital_or_clinic', 'Hospital or clinic'),
                _field('specialization', 'Specialization'),
                _field('qualification', 'Qualification'),
                _field('location', 'Location'),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _saving ? null : _submit,
                  icon: _saving ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.person_add_alt_1),
                  label: Text(_saving ? 'Saving…' : _editing ? 'Save Doctor details' : 'Register pending Doctor'),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _field(String key, String label, {bool requiredField = false, bool secret = false, TextInputType? keyboard}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: _fields[key],
          keyboardType: keyboard,
          obscureText: secret,
          decoration: InputDecoration(labelText: label),
          validator: (value) {
            final text = value?.trim() ?? '';
            if (requiredField && text.isEmpty) return '$label is required.';
            if (key == 'email' && text.isNotEmpty && !text.contains('@')) return 'Enter a valid email address.';
            if (key == 'password' && text.length < 12) return 'Use at least 12 characters.';
            return null;
          },
        ),
      );
}
