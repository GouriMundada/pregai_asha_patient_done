import 'dart:async';

import 'package:flutter/material.dart';

import '../data/patient_repository.dart';
import '../localization/app_language.dart';
import '../services/auth_api.dart';
import '../services/sync_service.dart';
import '../session/user_session.dart';
import '../theme/app_theme.dart';
import '../utils/validators.dart';
import '../widgets/app_button.dart';

class PatientInformationEditScreen extends StatefulWidget {
  final String patientId;
  final Map<String, dynamic> patient;

  const PatientInformationEditScreen({
    super.key,
    required this.patientId,
    required this.patient,
  });

  @override
  State<PatientInformationEditScreen> createState() =>
      _PatientInformationEditScreenState();
}

class _PatientInformationEditScreenState
    extends State<PatientInformationEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _age;
  late final TextEditingController _phone;
  late final TextEditingController _address;
  late String _language;
  bool _saving = false;

  String _t(String value) => AppLanguage.instance.translate(value);

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.patient['name']?.toString());
    _age = TextEditingController(text: widget.patient['age']?.toString());
    _phone = TextEditingController(text: widget.patient['phone']?.toString());
    _address =
        TextEditingController(text: widget.patient['address']?.toString());
    _language = widget.patient['preferred_language']?.toString() ?? 'English';
  }

  @override
  void dispose() {
    _name.dispose();
    _age.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final values = <String, Object?>{
      'name': _name.text.trim(),
      'age': int.parse(_age.text.trim()),
      'phone': _phone.text.trim(),
      'address': _address.text.trim(),
      'preferred_language': _language,
    };
    try {
      await AuthApi.updatePatient(
          widget.patientId, Map<String, dynamic>.from(values));
      try {
        await PatientRepository().updateRegistration(
          patientId: widget.patientId,
          ownerUserId: UserSession.currentUserId,
          values: values,
        );
        unawaited(SyncService.syncPending());
      } on Exception {
        // The authenticated server save succeeded. A remote-only patient may
        // not have a local registration to refresh.
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AuthApiException catch (error) {
      if (error.statusCode == null) {
        try {
          final savedLocally = await PatientRepository().updateRegistration(
            patientId: widget.patientId,
            ownerUserId: UserSession.currentUserId,
            values: values,
          );
          if (savedLocally && mounted) {
            unawaited(SyncService.syncPending());
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(
                    _t('Changes saved on this device. Sync is pending.'))));
            Navigator.of(context).pop(true);
            return;
          }
        } on Exception {
          // Keep the form open and show the original network failure.
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_t(error.message))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(title: Text(_t('Personal Information'))),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(AppMetrics.spaceL),
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: _t('Full Name')),
                validator: (value) =>
                    Validators.personName(value, label: _t('Full Name')),
              ),
              const SizedBox(height: AppMetrics.spaceM),
              TextFormField(
                controller: _age,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: _t('Age')),
                validator: Validators.wholeNumber(_t('Age'), min: 10, max: 60),
              ),
              const SizedBox(height: AppMetrics.spaceM),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: _t('Phone Number')),
                validator: Validators.indianMobile,
              ),
              const SizedBox(height: AppMetrics.spaceM),
              TextFormField(
                controller: _address,
                maxLines: 3,
                decoration: InputDecoration(labelText: _t('Address')),
                validator: (value) =>
                    Validators.requiredText(_t('Address'), value),
              ),
              const SizedBox(height: AppMetrics.spaceM),
              DropdownButtonFormField<String>(
                initialValue: _language,
                decoration:
                    InputDecoration(labelText: _t('Preferred Language')),
                items: ['English', 'Hindi', 'Marathi']
                    .map((value) => DropdownMenuItem(
                          value: value,
                          child: Text(value == 'Hindi' ? 'हिन्दी' : _t(value)),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _language = value);
                },
              ),
              const SizedBox(height: AppMetrics.spaceM),
              InputDecorator(
                decoration: InputDecoration(labelText: _t('Registered Email')),
                child: Text(
                    widget.patient['email']?.toString() ?? _t('Not recorded')),
              ),
              const SizedBox(height: AppMetrics.spaceL),
              AppButton(
                label: _t('Save Changes'),
                icon: Icons.save_outlined,
                isLoading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
