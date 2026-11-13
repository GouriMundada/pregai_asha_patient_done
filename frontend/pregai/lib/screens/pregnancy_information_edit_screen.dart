import 'package:flutter/material.dart';

import '../data/patient_repository.dart';
import '../localization/app_language.dart';
import '../services/sync_service.dart';
import '../theme/app_theme.dart';
import '../utils/validators.dart';
import '../widgets/app_button.dart';

class PregnancyInformationEditScreen extends StatefulWidget {
  final String patientId;
  final Map<String, dynamic>? pregnancy;

  const PregnancyInformationEditScreen({
    super.key,
    required this.patientId,
    this.pregnancy,
  });

  @override
  State<PregnancyInformationEditScreen> createState() =>
      _PregnancyInformationEditScreenState();
}

class _PregnancyInformationEditScreenState
    extends State<PregnancyInformationEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _gestation;
  late final TextEditingController _gravidity;
  late final TextEditingController _parity;
  DateTime? _lmp;
  String? _type;
  late bool _previousPreeclampsia;
  late bool _previousGdm;
  late bool _previousCSection;
  bool _saving = false;

  String _t(String value) => AppLanguage.instance.translate(value);

  static bool _storedBool(dynamic value) =>
      value == true || value == 1 || value == '1';

  @override
  void initState() {
    super.initState();
    final pregnancy = widget.pregnancy;
    _gestation = TextEditingController(
        text: pregnancy?['gestational_age_weeks']?.toString() ?? '');
    _gravidity =
        TextEditingController(text: pregnancy?['gravidity']?.toString() ?? '');
    _parity =
        TextEditingController(text: pregnancy?['parity']?.toString() ?? '');
    _lmp = DateTime.tryParse(pregnancy?['lmp']?.toString() ?? '');
    final storedType = pregnancy?['pregnancy_type']?.toString();
    _type = storedType == 'twinsOrMore' ? 'twins_or_more' : storedType;
    _previousPreeclampsia = _storedBool(pregnancy?['previous_preeclampsia']);
    _previousGdm = _storedBool(pregnancy?['previous_gestational_diabetes']);
    _previousCSection = _storedBool(pregnancy?['previous_c_section']);
  }

  @override
  void dispose() {
    _gestation.dispose();
    _gravidity.dispose();
    _parity.dispose();
    super.dispose();
  }

  String _date(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  Future<void> _selectLmp() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _lmp ?? today,
      firstDate: DateTime(today.year - 2),
      lastDate: today,
    );
    if (picked != null) setState(() => _lmp = picked);
  }

  DateTime? get _edd => _lmp?.add(const Duration(days: 280));

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_lmp == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_t('Select the last menstrual period date.'))));
      return;
    }
    if (_type == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t('Select a pregnancy type.'))));
      return;
    }
    final gestation = int.parse(_gestation.text.trim());
    final elapsedWeeks = DateTime.now().difference(_lmp!).inDays ~/ 7;
    if ((elapsedWeeks - gestation).abs() > 2) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_t('Gestational age must be consistent with LMP.'))));
      return;
    }
    final gravidity = int.parse(_gravidity.text.trim());
    final parity = int.parse(_parity.text.trim());
    if (parity >= gravidity) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t('Parity must be less than gravidity.'))));
      return;
    }
    setState(() => _saving = true);
    try {
      await PatientRepository().savePregnancy(
        pregnancyId: widget.pregnancy?['id']?.toString(),
        patientId: widget.patientId,
        lmp: _date(_lmp!),
        gestationalAgeWeeks: gestation,
        edd: _date(_edd!),
        gravidity: gravidity,
        parity: parity,
        pregnancyType: _type!,
        previousPreeclampsia: _previousPreeclampsia,
        previousGestationalDiabetes: _previousGdm,
        previousCSection: _previousCSection,
      );
      try {
        await SyncService.syncPending();
      } catch (_) {
        // The local transaction and durable outbox are already committed.
      }
      if (mounted) Navigator.of(context).pop(true);
    } on Exception catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_t(error.toString()))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(_t(widget.pregnancy == null
              ? 'Add Pregnancy Information'
              : 'Edit Pregnancy Information'))),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(AppMetrics.spaceL),
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_month_outlined),
                title: Text(_t('Last Menstrual Period (LMP)')),
                subtitle:
                    Text(_lmp == null ? _t('Not recorded') : _date(_lmp!)),
                trailing: const Icon(Icons.edit_calendar_outlined),
                onTap: _saving ? null : _selectLmp,
              ),
              InputDecorator(
                decoration: InputDecoration(
                    labelText: _t('Expected Date of Delivery (EDD)')),
                child: Text(
                    _edd == null ? _t('Calculated from LMP') : _date(_edd!)),
              ),
              const SizedBox(height: AppMetrics.spaceM),
              TextFormField(
                controller: _gestation,
                keyboardType: TextInputType.number,
                decoration:
                    InputDecoration(labelText: _t('Gestational Age (weeks)')),
                validator: Validators.wholeNumber(_t('Gestational age'),
                    min: 0, max: 42),
              ),
              const SizedBox(height: AppMetrics.spaceM),
              TextFormField(
                controller: _gravidity,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                    labelText: _t('Gravida (Total Pregnancies)')),
                validator:
                    Validators.wholeNumber(_t('Gravidity'), min: 1, max: 20),
              ),
              const SizedBox(height: AppMetrics.spaceM),
              TextFormField(
                controller: _parity,
                keyboardType: TextInputType.number,
                decoration:
                    InputDecoration(labelText: _t('Para (Previous Births)')),
                validator:
                    Validators.wholeNumber(_t('Parity'), min: 0, max: 20),
              ),
              const SizedBox(height: AppMetrics.spaceM),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: InputDecoration(labelText: _t('Pregnancy Type')),
                items: [
                  DropdownMenuItem(
                      value: 'singleton', child: Text(_t('Singleton'))),
                  DropdownMenuItem(
                      value: 'twins_or_more', child: Text(_t('Twins or More'))),
                ],
                onChanged: (value) => setState(() => _type = value),
              ),
              const SizedBox(height: AppMetrics.spaceM),
              Text(_t('Previous Pregnancy Complications'),
                  style: Theme.of(context).textTheme.titleMedium),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _previousPreeclampsia,
                title: Text(_t('Previous Preeclampsia')),
                onChanged: (value) =>
                    setState(() => _previousPreeclampsia = value ?? false),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _previousGdm,
                title: Text(_t('Previous Gestational Diabetes')),
                onChanged: (value) =>
                    setState(() => _previousGdm = value ?? false),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _previousCSection,
                title: Text(_t('Previous C-Section')),
                onChanged: (value) =>
                    setState(() => _previousCSection = value ?? false),
              ),
              Text(_t('Unchecked means no history reported.'),
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: AppMetrics.spaceL),
              AppButton(
                label: _t('Save Pregnancy Information'),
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
