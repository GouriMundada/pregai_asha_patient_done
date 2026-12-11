import 'dart:async';

import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../data/dummy_data.dart';
import '../data/patient_repository.dart';
import '../models/doctor_directory_entry.dart';
import '../services/sync_service.dart';
import 'doctor_directory_screen.dart';
import '../session/user_session.dart';
import '../models/patient.dart';
import '../theme/app_theme.dart';
import '../utils/validators.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import '../widgets/section_header.dart';

class PatientRegistrationScreen extends StatefulWidget {
  const PatientRegistrationScreen({super.key});

  @override
  State<PatientRegistrationScreen> createState() =>
      _PatientRegistrationScreenState();
}

class _PatientRegistrationScreenState extends State<PatientRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _addressController = TextEditingController();

  final _lmpController = TextEditingController();
  final _eddController = TextEditingController();
  final _gestAgeController = TextEditingController();

  final _emergencyNameController = TextEditingController();
  final _emergencyPhoneController = TextEditingController();

  final _notesController = TextEditingController();

  String? _preferredLanguage = 'English';
  int? _gravidity = 1;
  int? _parity = 0;
  PregnancyType _pregnancyType = PregnancyType.singleton;
  bool _previousPreeclampsia = false;
  bool _previousGdm = false;
  bool _previousCSection = false;
  String? _relationship = 'Spouse';

  bool _isSaving = false;
  String? _crossFieldError;
  String? _selectedDoctorId;
  String? _selectedDoctorName;

  final _gravidityOptions = List.generate(8, (i) => i + 1);
  final _parityOptions = List.generate(8, (i) => i);
  final _relationships = const [
    'Spouse',
    'Parent',
    'Sibling',
    'Relative',
    'Friend',
    'Other'
  ];

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _addressController.dispose();
    _lmpController.dispose();
    _eddController.dispose();
    _gestAgeController.dispose();
    _emergencyNameController.dispose();
    _emergencyPhoneController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickLmp() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year, now.month, now.day),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
                  primary: AppColors.primary,
                ),
          ),
          child: child!,
        );
      },
    );
    if (picked == null) return;

    _lmpController.text = _formatDate(picked);

    // EDD is calculated from LMP using Naegele's rule (LMP + 280 days)
    // rather than entered manually, so it always stays consistent with LMP.
    final edd = picked.add(const Duration(days: 280));
    _eddController.text = _formatDate(edd);
    setState(() {});
  }

  String _formatDate(DateTime date) {
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  Future<void> _savePatient() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLanguage.instance
              .translate('Please fill in all required fields.')),
        ),
      );
      return;
    }

    if (_preferredLanguage == null || _gravidity == null || _parity == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLanguage.instance
              .translate('Please complete all required selections.')),
        ),
      );
      return;
    }

    if (_parity! >= _gravidity!) {
      setState(() => _crossFieldError =
          'Parity must be less than gravidity for an ongoing pregnancy.');
      return;
    }
    final lmp = _parseDisplayDate(_lmpController.text);
    final ga = int.tryParse(_gestAgeController.text.trim());
    if (lmp == null || ga == null) return;
    final weeksFromLmp = DateTime.now().difference(lmp).inDays ~/ 7;
    if ((weeksFromLmp - ga).abs() > 2) {
      setState(() => _crossFieldError =
          'Gestational age differs from the LMP date by more than two weeks. Please check both values.');
      return;
    }
    setState(() => _crossFieldError = null);

    setState(() => _isSaving = true);

    try {
      final repository = PatientRepository();

      await repository.saveRegistration(
        name: _nameController.text.trim(),
        age: int.parse(_ageController.text.trim()),
        phone: _phoneController.text.trim(),
        email: _emailController.text.trim(),
        assignedDoctorId: _selectedDoctorId,
        address: _addressController.text.trim(),
        preferredLanguage: _preferredLanguage!,
        lmp: _lmpController.text.trim(),
        gestationalAgeWeeks: int.parse(_gestAgeController.text.trim()),
        edd: _eddController.text.trim(),
        gravidity: _gravidity!,
        parity: _parity!,
        pregnancyType: _pregnancyType.name,
        previousPreeclampsia: _previousPreeclampsia,
        previousGestationalDiabetes: _previousGdm,
        previousCSection: _previousCSection,
        emergencyContactName: _emergencyNameController.text.trim(),
        emergencyContactPhone: _emergencyPhoneController.text.trim(),
        emergencyContactRelationship: _relationship ?? '',
        notes: _notesController.text.trim(),
      );
      unawaited(SyncService.syncPending());

      if (!mounted) return;

      setState(() => _isSaving = false);

      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          icon: Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: AppColors.lightPink,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_circle_rounded,
              color: AppColors.success,
              size: 40,
            ),
          ),
          title: Text(
            AppLanguage.instance.translate('Success'),
            textAlign: TextAlign.center,
          ),
          content: Text(
            AppLanguage.instance.translate(
                'Patient and pregnancy details are saved on this device. Sync will be retried when the server is available.'),
            textAlign: TextAlign.center,
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: AppButton(
                label: AppLanguage.instance.translate("Done"),
                onPressed: () {
                  Navigator.of(context).pop();
                  Navigator.of(context).pop();
                },
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;

      setState(() => _isSaving = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '${AppLanguage.instance.translate('Failed to save patient')}: $e'),
        ),
      );
    }
  }

  Widget _buildDoctorSelector() {
    if (!UserSession.isPatient && !UserSession.isAshaWorker) {
      return const SizedBox.shrink();
    }
    final label = AppLanguage.instance.translate('Doctor (optional)');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppMetrics.spaceM),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: AppMetrics.spaceS),
          OutlinedButton.icon(
            onPressed: () async {
              final doctor = await Navigator.of(context).push<DoctorDirectoryEntry>(
                MaterialPageRoute(builder: (_) => const DoctorDirectoryScreen()),
              );
              if (doctor != null && mounted) {
                setState(() {
                  _selectedDoctorId = doctor.id;
                  _selectedDoctorName = doctor.fullName;
                });
              }
            },
            icon: const Icon(Icons.search),
            label: Text(_selectedDoctorName ?? 'Browse Doctor Directory'),
          ),
          if (_selectedDoctorId != null)
            TextButton(onPressed: () => setState(() { _selectedDoctorId = null; _selectedDoctorName = null; }), child: const Text('Clear selection')),
          const SizedBox(height: AppMetrics.spaceS),
          Text(
              UserSession.isPatient
                  ? 'Optional. Choosing a Doctor sends an assignment request for their acceptance.'
                  : 'Optional. You can leave this patient unassigned.',
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  DateTime? _parseDisplayDate(String value) {
    final parts = value.split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    final parsed = DateTime(year, month, day);
    return parsed.day == day && parsed.month == month && parsed.year == year
        ? parsed
        : null;
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(AppLanguage.instance.translate('Patient Registration'))),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppMetrics.spaceL),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLanguage.instance
                      .translate("Enter patient's basic information"),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppMetrics.spaceL),
                SectionHeader(
                  title: AppLanguage.instance.translate("Personal Information"),
                  icon: Icons.badge_outlined,
                ),
                AppTextField(
                  label: AppLanguage.instance.translate("Full Name"),
                  icon: Icons.person_outline,
                  isRequired: true,
                  controller: _nameController,
                  validator: Validators.personName,
                ),
                AppTextField(
                  label: AppLanguage.instance.translate("Age"),
                  icon: Icons.cake_outlined,
                  isRequired: true,
                  keyboardType: TextInputType.number,
                  controller: _ageController,
                  validator: Validators.wholeNumber('Age',
                      min: Validators.patientAgeMin,
                      max: Validators.patientAgeMax),
                ),
                AppTextField(
                  label: AppLanguage.instance.translate("Phone Number"),
                  icon: Icons.phone_outlined,
                  isRequired: true,
                  keyboardType: TextInputType.phone,
                  controller: _phoneController,
                  validator: Validators.indianMobile,
                ),
                AppTextField(
                  label: AppLanguage.instance.translate("Address"),
                  icon: Icons.location_on_outlined,
                  isRequired: true,
                  maxLines: 2,
                  controller: _addressController,
                  validator: (value) => Validators.requiredText(
                      AppLanguage.instance.translate("Address"), value),
                ),
                AppTextField(
                  label: AppLanguage.instance
                      .translate("Patient Email (for account linking)"),
                  icon: Icons.email_outlined,
                  keyboardType: TextInputType.emailAddress,
                  controller: _emailController,
                  validator: (value) => Validators.email(value),
                ),
                Text(
                    AppLanguage.instance.translate(
                        'If the patient has a verified PregAI account, enter its email to link this record. The account can also link it later using the same verified email.'),
                    style: Theme.of(context).textTheme.bodySmall),
                _buildDoctorSelector(),
                AppDropdownField<String>(
                  label: AppLanguage.instance.translate("Preferred Language"),
                  icon: Icons.translate_rounded,
                  isRequired: true,
                  value: _preferredLanguage,
                  items: DummyData.languageOptions,
                  itemLabel: (l) => l,
                  onChanged: (v) => setState(() => _preferredLanguage = v),
                ),
                const SizedBox(height: AppMetrics.spaceM),
                SectionHeader(
                  title:
                      AppLanguage.instance.translate("Pregnancy Information"),
                  icon: Icons.pregnant_woman_outlined,
                ),
                AppTextField(
                  label: AppLanguage.instance
                      .translate("Last Menstrual Period (LMP)"),
                  icon: Icons.calendar_today_outlined,
                  isRequired: true,
                  readOnly: true,
                  controller: _lmpController,
                  onTap: _pickLmp,
                  validator: (value) => Validators.requiredText(
                      AppLanguage.instance.translate("LMP"), value),
                ),
                AppTextField(
                  label:
                      AppLanguage.instance.translate("Gestational Age (weeks)"),
                  icon: Icons.timelapse_outlined,
                  isRequired: true,
                  keyboardType: TextInputType.number,
                  controller: _gestAgeController,
                  validator: Validators.wholeNumber('Gestational age',
                      min: 0, max: Validators.maxGestationalAgeWeeks),
                ),
                AppTextField(
                  label: AppLanguage.instance
                      .translate("Expected Delivery Date (EDD)"),
                  icon: Icons.event_available_outlined,
                  isRequired: true,
                  readOnly: true,
                  controller: _eddController,
                  hint: 'Auto-calculated from LMP',
                  validator: (value) => Validators.requiredText(
                      AppLanguage.instance.translate("EDD"), value),
                ),
                AppDropdownField<int>(
                  label: AppLanguage.instance
                      .translate("Gravidity (Total Pregnancies)"),
                  icon: Icons.repeat_rounded,
                  isRequired: true,
                  value: _gravidity,
                  items: _gravidityOptions,
                  itemLabel: (n) => n.toString(),
                  onChanged: (v) => setState(() => _gravidity = v),
                ),
                if (_crossFieldError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppMetrics.spaceM),
                    child: Text(_crossFieldError!,
                        style: const TextStyle(color: AppColors.danger)),
                  ),
                AppDropdownField<int>(
                  label: AppLanguage.instance
                      .translate("Parity (Previous Births)"),
                  icon: Icons.child_care_outlined,
                  isRequired: true,
                  value: _parity,
                  items: _parityOptions,
                  itemLabel: (n) => n.toString(),
                  onChanged: (v) => setState(() => _parity = v),
                ),
                AppDropdownField<PregnancyType>(
                  label: AppLanguage.instance.translate("Pregnancy Type"),
                  icon: Icons.groups_2_outlined,
                  isRequired: true,
                  value: _pregnancyType,
                  items: PregnancyType.values,
                  itemLabel: (p) => p.label,
                  onChanged: (v) =>
                      setState(() => _pregnancyType = v ?? _pregnancyType),
                ),
                const SizedBox(height: AppMetrics.spaceM),
                SectionHeader(
                  title: AppLanguage.instance.translate("Obstetric History"),
                  subtitle: AppLanguage.instance
                      .translate("From previous pregnancies, if any"),
                  icon: Icons.history_edu_outlined,
                ),
                _YesNoCard(
                  children: [
                    _YesNoRow(
                      label: AppLanguage.instance
                          .translate("Previous Preeclampsia"),
                      value: _previousPreeclampsia,
                      onChanged: (v) =>
                          setState(() => _previousPreeclampsia = v),
                    ),
                    _YesNoRow(
                      label: AppLanguage.instance
                          .translate("Previous Gestational Diabetes"),
                      value: _previousGdm,
                      onChanged: (v) => setState(() => _previousGdm = v),
                    ),
                    _YesNoRow(
                      label:
                          AppLanguage.instance.translate("Previous C-Section"),
                      value: _previousCSection,
                      onChanged: (v) => setState(() => _previousCSection = v),
                      isLast: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppMetrics.spaceM),
                SectionHeader(
                  title: AppLanguage.instance.translate("Emergency Contact"),
                  icon: Icons.contact_phone_outlined,
                ),
                AppTextField(
                  label:
                      AppLanguage.instance.translate("Emergency Contact Name"),
                  icon: Icons.person_pin_outlined,
                  isRequired: true,
                  controller: _emergencyNameController,
                  validator: (value) => Validators.personName(value,
                      label: AppLanguage.instance
                          .translate("Emergency contact name")),
                ),
                AppTextField(
                  label: AppLanguage.instance
                      .translate("Emergency Contact Number"),
                  icon: Icons.phone_in_talk_outlined,
                  isRequired: true,
                  keyboardType: TextInputType.phone,
                  controller: _emergencyPhoneController,
                  validator: (value) => Validators.indianMobile(value,
                      label: AppLanguage.instance
                          .translate("Emergency contact number")),
                ),
                AppDropdownField<String>(
                  label: AppLanguage.instance.translate("Relationship"),
                  icon: Icons.diversity_3_outlined,
                  value: _relationship,
                  items: _relationships,
                  itemLabel: (r) => r,
                  onChanged: (v) => setState(() => _relationship = v),
                ),
                const SizedBox(height: AppMetrics.spaceM),
                SectionHeader(
                  title:
                      AppLanguage.instance.translate("Additional Information"),
                  icon: Icons.notes_outlined,
                ),
                AppTextField(
                  label: AppLanguage.instance.translate("Notes / Remarks"),
                  icon: Icons.edit_note_outlined,
                  maxLines: 4,
                  controller: _notesController,
                ),
                const SizedBox(height: AppMetrics.spaceL),
                AppButton(
                  label: AppLanguage.instance.translate("Save Patient"),
                  icon: Icons.save_outlined,
                  isLoading: _isSaving,
                  onPressed: _savePatient,
                ),
                const SizedBox(height: AppMetrics.spaceL),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Card wrapper for a group of Yes/No obstetric-history toggles.
class _YesNoCard extends StatelessWidget {
  final List<Widget> children;
  const _YesNoCard({required this.children});

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Container(
      margin: const EdgeInsets.only(bottom: AppMetrics.spaceM),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppMetrics.buttonRadius),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }
}

class _YesNoRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool isLast;

  const _YesNoRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.isLast = false,
  });

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child:
                    Text(label, style: Theme.of(context).textTheme.bodyLarge),
              ),
              Switch(
                value: value,
                activeThumbColor: AppColors.primary,
                onChanged: onChanged,
              ),
            ],
          ),
        ),
        if (!isLast) const Divider(height: 1, indent: 16, endIndent: 16),
      ],
    );
  }
}
