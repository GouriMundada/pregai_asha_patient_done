import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../data/dummy_data.dart';
import '../data/patient_repository.dart';
import '../services/sync_service.dart';
import '../services/auth_api.dart';
import '../session/user_session.dart';
import '../models/patient.dart';
import '../theme/app_theme.dart';
import '../utils/validators.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import '../widgets/section_header.dart';
import 'pregnancy_information_edit_screen.dart';

class AncEntryScreen extends StatefulWidget {
  final String? patientName;
  final String? patientId;
  final String? pregnancyId;
  final PatientRepository? repository;

  const AncEntryScreen(
      {super.key,
      this.patientName,
      this.patientId,
      this.pregnancyId,
      this.repository});

  @override
  State<AncEntryScreen> createState() => _AncEntryScreenState();
}

class _AncEntryScreenState extends State<AncEntryScreen> {
  final _formKey = GlobalKey<FormState>();

  final _visitDateController = TextEditingController();
  final _gestAgeController = TextEditingController();
  final _visitNumberController = TextEditingController();

  // Blood pressure is captured as two separate fields — systolic and
  // diastolic — rather than one combined string, per the data dictionary.
  final _systolicController = TextEditingController();
  final _diastolicController = TextEditingController();

  final _weightController = TextEditingController();
  final _maternalHeartRateController = TextEditingController();
  final _fetalHeartRateController = TextEditingController();
  final _tempController = TextEditingController();

  final _hemoglobinController = TextEditingController();
  final _bloodGlucoseController = TextEditingController();

  final _notesController = TextEditingController();
  final _patientSearchController = TextEditingController();
  final _patientSearchFocusNode = FocusNode();

  UrineProtein? _urineProtein = UrineProtein.negative;
  GlucoseMeasurementType? _glucoseType = GlucoseMeasurementType.fasting;

  final Set<String> _selectedSymptoms = {};

  // Warning / danger signs are tracked individually rather than folded
  // into the general symptom chips, so each can be flagged on its own.
  bool _decreasedFetalMovement = false;
  bool _severeHeadacheOrBlurredVision = false;
  bool _epigastricOrRuqPain = false;
  bool _vaginalBleeding = false;
  bool _fluidLeakage = false;

  bool _isSaving = false;
  bool _loadingPatients = true;
  bool _isSearchFocused = false;
  bool _isPatientDropdownOpen = false;
  bool _loadingPregnancies = false;
  List<Map<String, Object?>> _patients = [];
  List<Map<String, Object?>> _pregnancies = [];
  String? _selectedPatientId;
  String? _selectedPregnancyId;
  String? _loadedPatientId;

  PatientRepository get _repository => widget.repository ?? PatientRepository();

  @override
  void initState() {
    super.initState();
    _patientSearchFocusNode.addListener(_handlePatientSearchFocusChange);
    final now = DateTime.now();
    _visitDateController.text = _formatDate(now);
    if (UserSession.canRecordAnc) {
      _loadPatients();
    } else {
      _loadingPatients = false;
    }
  }

  @override
  void dispose() {
    _visitDateController.dispose();
    _gestAgeController.dispose();
    _visitNumberController.dispose();
    _systolicController.dispose();
    _diastolicController.dispose();
    _weightController.dispose();
    _maternalHeartRateController.dispose();
    _fetalHeartRateController.dispose();
    _tempController.dispose();
    _hemoglobinController.dispose();
    _bloodGlucoseController.dispose();
    _notesController.dispose();
    _patientSearchController.dispose();
    _patientSearchFocusNode
      ..removeListener(_handlePatientSearchFocusChange)
      ..dispose();
    super.dispose();
  }

  void _handlePatientSearchFocusChange() {
    if (!mounted) return;
    final isFocused = _patientSearchFocusNode.hasFocus;
    if (_isSearchFocused == isFocused &&
        (isFocused || !_isPatientDropdownOpen)) {
      return;
    }
    setState(() {
      _isSearchFocused = isFocused;
      if (!isFocused) _isPatientDropdownOpen = false;
    });
  }

  bool get _showPatientDropdown =>
      _isSearchFocused && _isPatientDropdownOpen && _patients.isNotEmpty;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (picked != null) {
      _visitDateController.text = '${picked.day.toString().padLeft(2, '0')}/'
          '${picked.month.toString().padLeft(2, '0')}/${picked.year}';
    }
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';

  Future<void> _loadPatients() async {
    var localRows = <Map<String, Object?>>[];
    try {
      localRows = await _repository
          .getRegistrations(ownerUserId: UserSession.currentUserId)
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // Continue with the authenticated patient API when local storage is
      // unavailable or has no registration for this account.
    }
    final rowsById = <String, Map<String, Object?>>{};
    for (final row in localRows) {
      final id = row['record_uuid']?.toString();
      if (id != null && id.isNotEmpty) rowsById[id] = row;
    }
    try {
      final remoteRows =
          await AuthApi.getPatients().timeout(const Duration(seconds: 22));
      for (final remote in remoteRows) {
        final id = (remote['id'] ?? remote['record_uuid'])?.toString();
        if (id == null || id.isEmpty) continue;
        final local = rowsById[id];
        final pending = local?['sync_status'] == 'pending';
        rowsById[id] = {
          ...?local,
          ...remote,
          if (pending) ...?local,
          'record_uuid': id,
          'sync_status':
              pending ? 'pending' : (remote['sync_status'] ?? 'synced'),
        };
      }
    } on AuthApiException {
      // Locally registered patients remain available while offline.
    } on TimeoutException {
      // Keep locally registered patients available if the API stalls.
    } catch (_) {
      // A malformed or unavailable remote response must not block ANC entry.
    }
    if (widget.patientId != null && !rowsById.containsKey(widget.patientId)) {
      try {
        final remote = await AuthApi.getPatient(widget.patientId!);
        rowsById[widget.patientId!] = {
          ...Map<String, Object?>.from(remote),
          'record_uuid': remote['id']?.toString() ?? widget.patientId,
        };
      } on AuthApiException {
        // Use the patient details passed by the caller if available.
        if (widget.patientName?.trim().isNotEmpty == true) {
          rowsById[widget.patientId!] = {
            'record_uuid': widget.patientId,
            'name': widget.patientName,
          };
        }
      } on TimeoutException {
        if (widget.patientName?.trim().isNotEmpty == true) {
          rowsById[widget.patientId!] = {
            'record_uuid': widget.patientId,
            'name': widget.patientName,
          };
        }
      } catch (_) {
        if (widget.patientName?.trim().isNotEmpty == true) {
          rowsById[widget.patientId!] = {
            'record_uuid': widget.patientId,
            'name': widget.patientName,
          };
        }
      }
    }
    final rows = rowsById.values.toList()
      ..sort((a, b) => _patientLabel(a).compareTo(_patientLabel(b)));
    if (!mounted) return;
    setState(() {
      _patients = rows;
      _selectedPatientId = widget.patientId ??
          (rows.isNotEmpty ? rows.first['record_uuid']?.toString() : null);
      final selected = rows.where(
        (row) => row['record_uuid']?.toString() == _selectedPatientId,
      );
      if (selected.isNotEmpty) {
        _patientSearchController.text = _patientLabel(selected.first);
      }
      _isPatientDropdownOpen = false;
      _loadingPatients = false;
    });
    if (_selectedPatientId != null) await _loadPregnancies(_selectedPatientId!);
  }

  String _patientLabel(Map<String, Object?> patient) {
    final name = patient['name']?.toString().trim() ?? '';
    final id = patient['record_uuid']?.toString() ?? '';
    final uuid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    if (name.isNotEmpty && name != id && !uuid.hasMatch(name)) return name;
    final email = patient['email']?.toString().trim() ?? '';
    return email.isNotEmpty ? email : AppLanguage.instance.translate('Patient');
  }

  String? _selectedPatientLabel() {
    for (final patient in _patients) {
      if (patient['record_uuid']?.toString() == _selectedPatientId) {
        return _patientLabel(patient);
      }
    }
    if (_selectedPatientId == null) return null;
    final fallback = widget.patientName?.trim();
    return fallback == null || fallback.isEmpty ? null : fallback;
  }

  Map<String, Object?>? get _selectedPregnancy {
    for (final pregnancy in _pregnancies) {
      if (pregnancy['id']?.toString() == _selectedPregnancyId) {
        return pregnancy;
      }
    }
    return null;
  }

  List<Map<String, Object?>> _mergeRecords(
    List<Map<String, Object?>> local,
    dynamic remoteRows,
  ) {
    final byId = <String, Map<String, Object?>>{};
    if (remoteRows is List) {
      for (final row in remoteRows.whereType<Map>()) {
        final mapped = Map<String, Object?>.from(row);
        final id = mapped['id']?.toString();
        if (id != null && id.isNotEmpty) byId[id] = mapped;
      }
    }
    for (final row in local) {
      final id = row['id']?.toString();
      if (id == null || id.isEmpty) continue;
      if (row['sync_status'] == 'pending' || !byId.containsKey(id)) {
        byId[id] = row;
      }
    }
    return byId.values.toList()
      ..sort((a, b) => (b['created_at'] ?? b['visit_date'] ?? '')
          .toString()
          .compareTo((a['created_at'] ?? a['visit_date'] ?? '').toString()));
  }

  Future<void> _loadPregnancies(String patientId,
      {bool refreshFormValues = false}) async {
    if (mounted) setState(() => _loadingPregnancies = true);
    var records = <Map<String, Object?>>[];
    var visits = <Map<String, Object?>>[];
    try {
      records = await _repository
          .getPregnancies(patientId)
          .timeout(const Duration(seconds: 8));
      visits = await _repository
          .getAncVisits(patientId)
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      // A preselected server record remains usable without a local cache.
    }
    try {
      final remote = await AuthApi.getPatient(patientId)
          .timeout(const Duration(seconds: 22));
      records = _mergeRecords(records, remote['pregnancies']);
      visits = _mergeRecords(visits, remote['anc_visits']);
    } on AuthApiException {
      // Keep saved local pregnancy and visit rows available offline.
    } on TimeoutException {
      // Keep any locally saved clinical information available offline.
    } catch (_) {
      // Ignore malformed server data and retain any valid local information.
    }
    if (!mounted) return;
    setState(() {
      _pregnancies = records;
      final preferredId = widget.pregnancyId ??
          (_selectedPatientId == patientId ? _selectedPregnancyId : null);
      _selectedPregnancyId = records.any(
        (row) => row['id']?.toString() == preferredId,
      )
          ? preferredId
          : (records.isNotEmpty ? records.first['id']?.toString() : null);
      final selected = records.where(
        (row) => row['id']?.toString() == _selectedPregnancyId,
      );
      final ga =
          selected.isNotEmpty ? selected.first['gestational_age_weeks'] : null;
      if (ga != null &&
          (refreshFormValues ||
              _loadedPatientId != patientId ||
              _gestAgeController.text.isEmpty)) {
        _gestAgeController.text = ga.toString();
      }
      if (refreshFormValues ||
          _loadedPatientId != patientId ||
          _visitNumberController.text.isEmpty) {
        _visitNumberController.text = (visits.length + 1).toString();
      }
      _loadedPatientId = patientId;
      _loadingPregnancies = false;
    });
  }

  Future<void> _addPregnancyInformation() async {
    final patientId = _selectedPatientId;
    if (patientId == null) return;
    final added = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PregnancyInformationEditScreen(
        patientId: patientId,
      ),
    ));
    if (added == true && mounted) {
      await _loadPregnancies(patientId, refreshFormValues: true);
    }
  }

  Future<void> _editPregnancy(Map<String, Object?> pregnancy) async {
    final patientId = _selectedPatientId;
    if (patientId == null) return;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PregnancyInformationEditScreen(
        patientId: patientId,
        pregnancy: Map<String, dynamic>.from(pregnancy),
      ),
    ));
    if (saved == true && mounted) {
      await _loadPregnancies(patientId, refreshFormValues: true);
    }
  }

  Future<void> _selectPatient(Map<String, Object?> patient) async {
    final id = patient['record_uuid']?.toString();
    if (id == null || id.isEmpty || id == _selectedPatientId) {
      setState(() => _isPatientDropdownOpen = false);
      _patientSearchFocusNode.unfocus();
      return;
    }
    setState(() {
      _selectedPatientId = id;
      _patientSearchController.text = _patientLabel(patient);
      _isPatientDropdownOpen = false;
      _selectedPregnancyId = null;
      _pregnancies = [];
      _loadedPatientId = null;
      _gestAgeController.clear();
      _visitNumberController.clear();
    });
    _patientSearchFocusNode.unfocus();
    await _loadPregnancies(id);
  }

  Future<void> _saveAnc() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(AppLanguage.instance
                .translate('Please fill in all required fields.'))),
      );
      return;
    }
    if (_selectedPatientId == null || _selectedPregnancyId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(AppLanguage.instance.translate(_selectedPatientId ==
                    null
                ? 'Select a registered patient before entering an ANC visit.'
                : 'Add or select saved pregnancy information before entering an ANC visit.'))),
      );
      return;
    }
    if (!UserSession.canRecordAnc) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLanguage.instance.translate(
              'Only authorized health workers can record ANC visits.')),
        ),
      );
      return;
    }
    setState(() => _isSaving = true);
    try {
      final parsedDate = _parseDisplayDate(_visitDateController.text);
      if (parsedDate == null) {
        throw const FormatException('Choose a valid visit date.');
      }
      final glucoseType = switch (_glucoseType) {
        GlucoseMeasurementType.fasting => 'fasting',
        GlucoseMeasurementType.random => 'random',
        GlucoseMeasurementType.twoHourPostGlucose => 'post_ogtt',
        null => null,
      };
      await _repository.saveAncVisit(values: {
        'patient_id': _selectedPatientId!,
        'pregnancy_id': _selectedPregnancyId!,
        'visit_date':
            '${parsedDate.year.toString().padLeft(4, '0')}-${parsedDate.month.toString().padLeft(2, '0')}-${parsedDate.day.toString().padLeft(2, '0')}',
        'visit_number': int.parse(_visitNumberController.text.trim()),
        'gestational_age_weeks': int.parse(_gestAgeController.text.trim()),
        'systolic_bp': int.parse(_systolicController.text.trim()),
        'diastolic_bp': int.parse(_diastolicController.text.trim()),
        'maternal_heart_rate':
            int.parse(_maternalHeartRateController.text.trim()),
        'fetal_heart_rate': int.parse(_fetalHeartRateController.text.trim()),
        'weight': double.parse(_weightController.text.trim()),
        'temperature': _tempController.text.trim().isEmpty
            ? null
            : double.parse(_tempController.text.trim()),
        'hemoglobin': _hemoglobinController.text.trim().isEmpty
            ? null
            : double.parse(_hemoglobinController.text.trim()),
        'urine_protein': _urineProtein?.label,
        'blood_glucose': double.parse(_bloodGlucoseController.text.trim()),
        'blood_glucose_type': glucoseType,
        'symptoms': jsonEncode(_selectedSymptoms.toList()),
        'decreased_fetal_movement': _decreasedFetalMovement,
        'severe_headache_blurred_vision': _severeHeadacheOrBlurredVision,
        'epigastric_ruq_pain': _epigastricOrRuqPain,
        'vaginal_bleeding': _vaginalBleeding,
        'fluid_leakage': _fluidLeakage,
        'notes': _notesController.text.trim(),
      });
      unawaited(SyncService.syncPending().then<void>(
        (_) {},
        onError: (Object _) {},
      ));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(AppLanguage.instance.translate(
                'ANC visit saved on this device. Sync is pending.'))),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(e is FormatException
                ? AppLanguage.instance.translate(e.message).toString()
                : 'Unable to save this ANC visit on the device.')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  DateTime? _parseDisplayDate(String value) {
    final parts = value.split('/');
    if (parts.length != 3) return null;
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day == null || month == null || year == null) return null;
    final result = DateTime(year, month, day);
    return result.day == day && result.month == month && result.year == year
        ? result
        : null;
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    if (!UserSession.canRecordAnc) {
      return Scaffold(
        appBar: AppBar(
            title: Text(AppLanguage.instance.translate('ANC Entry'))),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(AppMetrics.spaceL),
              child: Text(
                AppLanguage.instance.translate(
                    'Only authorized health workers can record ANC visits.'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(AppLanguage.instance.translate('ANC Entry'))),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppMetrics.spaceL),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _selectedPatientLabel() == null
                      ? AppLanguage.instance
                          .translate('Record antenatal care information')
                      : '${AppLanguage.instance.translate('Recording antenatal care for')} ${_selectedPatientLabel()}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: AppMetrics.spaceL),

                if (_loadingPatients)
                  const Padding(
                    padding: EdgeInsets.only(bottom: AppMetrics.spaceM),
                    child: LinearProgressIndicator(),
                  ),

                SectionHeader(
                  title: AppLanguage.instance.translate("Visit Information"),
                  icon: Icons.event_note_outlined,
                ),
                if (!_loadingPatients) ...[
                  TapRegion(
                    onTapOutside: (_) {
                      setState(() => _isPatientDropdownOpen = false);
                      _patientSearchFocusNode.unfocus();
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _patientSearchController,
                          focusNode: _patientSearchFocusNode,
                          autofocus: false,
                          decoration: InputDecoration(
                            labelText: AppLanguage.instance
                                .translate('Search patient...'),
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: _patientSearchController.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip:
                                        AppLanguage.instance.translate('Clear'),
                                    onPressed: () {
                                      _patientSearchController.clear();
                                      setState(() => _isPatientDropdownOpen =
                                          _isSearchFocused);
                                    },
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                          ),
                          onTap: () {
                            FocusScope.of(context)
                                .requestFocus(_patientSearchFocusNode);
                            setState(() => _isPatientDropdownOpen = true);
                          },
                          onChanged: (value) => setState(() {
                            if (_selectedPatientLabel()?.toLowerCase() !=
                                value.trim().toLowerCase()) {
                              _selectedPatientId = null;
                              _selectedPregnancyId = null;
                              _pregnancies = [];
                            }
                          }),
                        ),
                        if (_showPatientDropdown)
                          Card(
                            key: const ValueKey('anc-patient-dropdown'),
                            margin:
                                const EdgeInsets.only(top: AppMetrics.spaceS),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 240),
                              child: ListView(
                                shrinkWrap: true,
                                children: _patients.where((patient) {
                                  final query = _patientSearchController.text
                                      .trim()
                                      .toLowerCase();
                                  final name =
                                      _patientLabel(patient).toLowerCase();
                                  final email = patient['email']
                                          ?.toString()
                                          .toLowerCase() ??
                                      '';
                                  return query.isEmpty ||
                                      name.contains(query) ||
                                      email.contains(query);
                                }).map((patient) {
                                  final id = patient['record_uuid']?.toString();
                                  return ListTile(
                                    leading: const Icon(
                                        Icons.person_outline_rounded),
                                    title: Text(_patientLabel(patient)),
                                    trailing: id == _selectedPatientId
                                        ? const Icon(Icons.check_circle,
                                            color: AppColors.primary)
                                        : null,
                                    onTap: () => _selectPatient(patient),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_selectedPatientId != null)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.person_rounded,
                            color: AppColors.primary),
                        title: Text(_patientLabel(_patients.firstWhere(
                          (row) =>
                              row['record_uuid']?.toString() ==
                              _selectedPatientId,
                          orElse: () => {
                            'record_uuid': _selectedPatientId,
                            'name': widget.patientName,
                          },
                        ))),
                        subtitle: Text(
                            AppLanguage.instance.translate('Selected Patient')),
                      ),
                    ),
                ],
                if (!_loadingPatients && _patients.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppMetrics.spaceM),
                    child: Text(AppLanguage.instance.translate(
                        'No registered patients are available for this account.')),
                  ),
                if (_selectedPatientId != null)
                  SectionHeader(
                    title:
                        AppLanguage.instance.translate('Pregnancy Information'),
                    icon: Icons.pregnant_woman_outlined,
                  ),
                if (_loadingPregnancies)
                  const Padding(
                    padding: EdgeInsets.only(bottom: AppMetrics.spaceM),
                    child: LinearProgressIndicator(),
                  ),
                if (_selectedPatientId != null &&
                    !_loadingPregnancies &&
                    _pregnancies.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(AppMetrics.spaceM),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(AppLanguage.instance.translate(
                              'No saved pregnancy information exists for this patient.')),
                          const SizedBox(height: AppMetrics.spaceS),
                          AppButton(
                            label: AppLanguage.instance
                                .translate('Add Pregnancy Information'),
                            icon: Icons.add_circle_outline_rounded,
                            onPressed: _addPregnancyInformation,
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_selectedPatientId != null &&
                    !_loadingPregnancies &&
                    _selectedPregnancy != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.pregnant_woman_outlined,
                          color: AppColors.primary),
                      title: Text(AppLanguage.instance
                          .translate('Pregnancy information loaded')),
                      subtitle: Text(
                        '${AppLanguage.instance.translate('LMP')}: ${_selectedPregnancy!['lmp'] ?? AppLanguage.instance.translate('Not recorded')}\n'
                        '${AppLanguage.instance.translate('EDD')}: ${_selectedPregnancy!['edd'] ?? AppLanguage.instance.translate('Not recorded')}\n'
                        '${AppLanguage.instance.translate('Gestational Age (weeks)')}: ${_selectedPregnancy!['gestational_age_weeks'] ?? AppLanguage.instance.translate('Not recorded')}\n'
                        '${AppLanguage.instance.translate('Gravida (Total Pregnancies)')}: ${_selectedPregnancy!['gravidity'] ?? AppLanguage.instance.translate('Not recorded')} / '
                        '${AppLanguage.instance.translate('Para (Previous Births)')}: ${_selectedPregnancy!['parity'] ?? AppLanguage.instance.translate('Not recorded')}',
                      ),
                      isThreeLine: true,
                      trailing: IconButton(
                        tooltip: AppLanguage.instance
                            .translate('Edit Pregnancy Information'),
                        onPressed: () => _editPregnancy(_selectedPregnancy!),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                    ),
                  ),
                if (_selectedPatientId != null &&
                    !_loadingPregnancies &&
                    _pregnancies.length > 1)
                  AppDropdownField<String>(
                    label: AppLanguage.instance.translate("Pregnancy"),
                    icon: Icons.pregnant_woman_outlined,
                    isRequired: true,
                    value: _selectedPregnancyId,
                    items: _pregnancies
                        .map((row) => row['id'].toString())
                        .toList(),
                    itemLabel: (id) => _pregnancies
                        .firstWhere((row) => row['id'] == id)['lmp']
                        .toString(),
                    onChanged: (id) => setState(() {
                      _selectedPregnancyId = id;
                      final pregnancy = _pregnancies.firstWhere(
                        (row) => row['id']?.toString() == id,
                      );
                      _gestAgeController.text =
                          pregnancy['gestational_age_weeks']?.toString() ?? '';
                    }),
                  ),
                if (UserSession.isPatient)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppMetrics.spaceM),
                    child: Text(AppLanguage.instance.translate(
                        'Only authorized health workers can record ANC visits.')),
                  ),
                AppTextField(
                  label: AppLanguage.instance.translate("Visit Date"),
                  icon: Icons.calendar_today_outlined,
                  isRequired: true,
                  readOnly: true,
                  controller: _visitDateController,
                  onTap: _pickDate,
                  validator: (value) => Validators.requiredText(
                      AppLanguage.instance.translate("Visit date"), value),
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
                  label: AppLanguage.instance.translate("ANC Visit Number"),
                  icon: Icons.numbers_outlined,
                  isRequired: true,
                  keyboardType: TextInputType.number,
                  controller: _visitNumberController,
                  validator: Validators.wholeNumber('ANC visit number',
                      min: 1, max: 1000),
                ),

                const SizedBox(height: AppMetrics.spaceM),
                SectionHeader(
                  title: AppLanguage.instance.translate("Vital Signs"),
                  icon: Icons.monitor_heart_outlined,
                ),
                // Systolic / Diastolic BP are captured as two distinct
                // numeric fields, side by side, instead of a single
                // combined "120/80" text value.
                Row(
                  children: [
                    Expanded(
                      child: AppTextField(
                        label: AppLanguage.instance.translate("Systolic BP"),
                        icon: Icons.arrow_upward_rounded,
                        isRequired: true,
                        hint: 'mmHg',
                        keyboardType: TextInputType.number,
                        controller: _systolicController,
                        validator: Validators.measurement('Systolic BP',
                            integerOnly: true),
                      ),
                    ),
                    const SizedBox(width: AppMetrics.spaceM),
                    Expanded(
                      child: AppTextField(
                        label: AppLanguage.instance.translate("Diastolic BP"),
                        icon: Icons.arrow_downward_rounded,
                        isRequired: true,
                        hint: 'mmHg',
                        keyboardType: TextInputType.number,
                        controller: _diastolicController,
                        validator: Validators.measurement('Diastolic BP',
                            integerOnly: true),
                      ),
                    ),
                  ],
                ),
                AppTextField(
                  label: AppLanguage.instance
                      .translate("Maternal Heart Rate (bpm)"),
                  icon: Icons.favorite_border_rounded,
                  isRequired: true,
                  keyboardType: TextInputType.number,
                  controller: _maternalHeartRateController,
                  validator: Validators.measurement('Maternal heart rate',
                      integerOnly: true),
                ),
                AppTextField(
                  label:
                      AppLanguage.instance.translate("Fetal Heart Rate (bpm)"),
                  icon: Icons.child_friendly_outlined,
                  isRequired: true,
                  keyboardType: TextInputType.number,
                  controller: _fetalHeartRateController,
                  validator: Validators.measurement('Fetal heart rate',
                      integerOnly: true),
                ),
                AppTextField(
                  label: AppLanguage.instance.translate("Weight (kg)"),
                  icon: Icons.monitor_weight_outlined,
                  isRequired: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  controller: _weightController,
                  validator: Validators.measurement('Weight'),
                ),
                AppTextField(
                  label: AppLanguage.instance.translate("Temperature (°C)"),
                  icon: Icons.thermostat_outlined,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  controller: _tempController,
                  validator:
                      Validators.measurement('Temperature', required: false),
                ),

                const SizedBox(height: AppMetrics.spaceM),
                SectionHeader(
                  title:
                      AppLanguage.instance.translate("Laboratory Information"),
                  icon: Icons.science_outlined,
                ),
                AppTextField(
                  label: AppLanguage.instance.translate("Hemoglobin (g/dL)"),
                  icon: Icons.water_drop_outlined,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  controller: _hemoglobinController,
                  validator: Validators.measurement('Hemoglobin',
                      required: false, allowZero: true),
                ),
                AppDropdownField<UrineProtein>(
                  label: AppLanguage.instance.translate("Urine Protein"),
                  icon: Icons.opacity_outlined,
                  isRequired: true,
                  value: _urineProtein,
                  items: UrineProtein.values,
                  itemLabel: (u) => u.label,
                  onChanged: (v) => setState(() => _urineProtein = v),
                ),
                // Blood glucose is only meaningful together with the
                // measurement type it was taken under — a value alone
                // (without knowing fasting/random/post-glucose) can't be
                // interpreted, so both are required together.
                AppTextField(
                  label:
                      AppLanguage.instance.translate("Blood Glucose (mg/dL)"),
                  icon: Icons.bloodtype_outlined,
                  isRequired: true,
                  keyboardType: TextInputType.number,
                  controller: _bloodGlucoseController,
                  validator: Validators.measurement('Blood glucose',
                      integerOnly: true),
                ),
                AppDropdownField<GlucoseMeasurementType>(
                  label: AppLanguage.instance.translate("Measurement Type"),
                  icon: Icons.schedule_outlined,
                  isRequired: true,
                  value: _glucoseType,
                  items: GlucoseMeasurementType.values,
                  itemLabel: (g) => g.label,
                  onChanged: (v) => setState(() => _glucoseType = v),
                ),

                const SizedBox(height: AppMetrics.spaceM),
                SectionHeader(
                  title: AppLanguage.instance.translate("Symptoms"),
                  subtitle:
                      AppLanguage.instance.translate("Select all that apply"),
                  icon: Icons.sick_outlined,
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: DummyData.ancSymptomOptions.map((symptom) {
                    final selected = _selectedSymptoms.contains(symptom);
                    return FilterChip(
                      label: Text(symptom),
                      selected: selected,
                      showCheckmark: false,
                      avatar: selected
                          ? const Icon(Icons.check_circle,
                              size: 18, color: Colors.white)
                          : null,
                      onSelected: (value) {
                        setState(() {
                          if (value) {
                            _selectedSymptoms.add(symptom);
                          } else {
                            _selectedSymptoms.remove(symptom);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),

                const SizedBox(height: AppMetrics.spaceL),
                SectionHeader(
                  title: AppLanguage.instance.translate("Warning Signs"),
                  subtitle: AppLanguage.instance
                      .translate("Danger signs requiring urgent attention"),
                  icon: Icons.warning_amber_rounded,
                ),
                _WarningSignsCard(
                  children: [
                    _WarningToggle(
                      label: AppLanguage.instance
                          .translate("Decreased Fetal Movement"),
                      value: _decreasedFetalMovement,
                      onChanged: (v) =>
                          setState(() => _decreasedFetalMovement = v),
                    ),
                    _WarningToggle(
                      label: AppLanguage.instance
                          .translate("Severe Headache/Blurred Vision"),
                      value: _severeHeadacheOrBlurredVision,
                      onChanged: (v) =>
                          setState(() => _severeHeadacheOrBlurredVision = v),
                    ),
                    _WarningToggle(
                      label:
                          AppLanguage.instance.translate("Epigastric/RUQ Pain"),
                      value: _epigastricOrRuqPain,
                      onChanged: (v) =>
                          setState(() => _epigastricOrRuqPain = v),
                    ),
                    _WarningToggle(
                      label: AppLanguage.instance.translate("Vaginal Bleeding"),
                      value: _vaginalBleeding,
                      onChanged: (v) => setState(() => _vaginalBleeding = v),
                    ),
                    _WarningToggle(
                      label: AppLanguage.instance.translate("Fluid Leakage"),
                      value: _fluidLeakage,
                      onChanged: (v) => setState(() => _fluidLeakage = v),
                      isLast: true,
                    ),
                  ],
                ),

                const SizedBox(height: AppMetrics.spaceL),
                SectionHeader(
                  title: AppLanguage.instance.translate("Clinical Notes"),
                  icon: Icons.description_outlined,
                ),
                AppTextField(
                  label: AppLanguage.instance.translate("Notes"),
                  hint: 'Enter any clinical observations...',
                  maxLines: 5,
                  controller: _notesController,
                ),

                const SizedBox(height: AppMetrics.spaceL),
                AppButton(
                  label: AppLanguage.instance.translate("Save ANC Data"),
                  icon: Icons.save_outlined,
                  isLoading: _isSaving,
                  onPressed: _saveAnc,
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

/// Card wrapper for the warning-sign toggles, styled with a red tint
/// so it visually reads as more urgent than the routine symptom chips.
class _WarningSignsCard extends StatelessWidget {
  final List<Widget> children;
  const _WarningSignsCard({required this.children});

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Container(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppMetrics.buttonRadius),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.25)),
        boxShadow: [
          BoxShadow(
            color: AppColors.danger.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }
}

class _WarningToggle extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool isLast;

  const _WarningToggle({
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
              Icon(
                value ? Icons.error_rounded : Icons.circle_outlined,
                size: 18,
                color: value ? AppColors.danger : AppColors.greyText,
              ),
              const SizedBox(width: 10),
              Expanded(
                child:
                    Text(label, style: Theme.of(context).textTheme.bodyLarge),
              ),
              Switch(
                value: value,
                activeThumbColor: AppColors.danger,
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
