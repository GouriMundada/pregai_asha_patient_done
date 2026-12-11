import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/patient_repository.dart';
import '../localization/app_language.dart';
import '../models/doctor_directory_entry.dart';
import '../services/auth_api.dart';
import '../services/sync_service.dart';
import '../session/user_session.dart';
import '../theme/app_theme.dart';
import 'anc_entry_screen.dart';
import 'patient_information_edit_screen.dart';
import 'pregnancy_information_edit_screen.dart';
import 'risk_assessment_screen.dart';
import 'risk_result_screen.dart';
import 'doctor_directory_screen.dart';

class PatientDetailsScreen extends StatefulWidget {
  final String patientId;
  final Map<String, dynamic>? initialPatient;
  final PatientRepository? repository;

  const PatientDetailsScreen(
      {super.key,
      required this.patientId,
      this.initialPatient,
      this.repository});

  @override
  State<PatientDetailsScreen> createState() => _PatientDetailsScreenState();
}

class _PatientDetailsScreenState extends State<PatientDetailsScreen> {
  Map<String, dynamic>? _patient;
  bool _loading = true;
  bool _refreshing = false;
  bool _assigningDoctor = false;
  bool _offline = false;
  String? _loadError;

  PatientRepository get _repository => widget.repository ?? PatientRepository();

  String _t(String value) => AppLanguage.instance.translate(value);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    if (refresh && mounted) setState(() => _refreshing = true);
    Map<String, dynamic>? patient;
    var offline = false;
    String? loadError;
    try {
      patient = await AuthApi.getPatient(widget.patientId);
    } on AuthApiException catch (error) {
      if (error.statusCode == null ||
          error.statusCode! >= 500 ||
          (error.statusCode == 404 && !UserSession.isDoctor)) {
        offline = true;
      } else {
        loadError = error.message;
      }
    }
    if (loadError == null) {
      try {
        final local = await _repository.getRegistration(widget.patientId,
            ownerUserId: UserSession.currentUserId);
        final localPregnancies =
            await _repository.getPregnancies(widget.patientId);
        final localVisits = await _repository.getAncVisits(widget.patientId);
        if (patient == null) {
          patient = widget.initialPatient;
          if (local != null) {
            patient = Map<String, dynamic>.from(local)
              ..['id'] = widget.patientId;
          }
          if (patient != null) {
            patient['pregnancies'] = localPregnancies;
            patient['anc_visits'] = localVisits;
            patient['risk_assessments'] = const <Map<String, dynamic>>[];
          }
        } else {
          patient = Map<String, dynamic>.from(patient);
          if (local != null && local['sync_status'] == 'pending') {
            for (final key in const [
              'name',
              'age',
              'phone',
              'address',
              'preferred_language',
              'assigned_doctor_id',
              'assigned_doctor_email',
            ]) {
              if (local[key] != null) patient[key] = local[key];
            }
          }
          patient['pregnancies'] =
              _mergeRows(patient['pregnancies'], localPregnancies, idKey: 'id');
          patient['anc_visits'] =
              _mergeRows(patient['anc_visits'], localVisits, idKey: 'id');
        }
      } on Exception {
        if (patient == null) {
          loadError = _t('Could not load patient information.');
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _patient = patient;
      _offline = offline;
      _loading = false;
      _refreshing = false;
      _loadError = loadError;
    });
  }

  Future<void> _assignDoctor() async {
    if (_assigningDoctor) return;
    final doctor = await Navigator.of(context).push<DoctorDirectoryEntry>(
      MaterialPageRoute(builder: (_) => const DoctorDirectoryScreen()),
    );
    if (doctor == null || !mounted) return;

    setState(() => _assigningDoctor = true);
    final assignment = <String, dynamic>{'assigned_doctor_id': doctor.id};
    final localAssignment = <String, dynamic>{
      ...assignment,
      // Clear a cached legacy email so the queued ID assignment is unambiguous.
      'assigned_doctor_email': '',
    };
    try {
      await AuthApi.updatePatient(widget.patientId, assignment);
      try {
        await _repository.updateRegistration(
          patientId: widget.patientId,
          ownerUserId: UserSession.currentUserId,
          values: localAssignment,
          queueSync: false,
        );
      } on Exception {
        // A server-only record does not require a local copy.
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_t('Doctor assignment saved.'))),
      );
      await _load(refresh: true);
    } on AuthApiException catch (error) {
      if ((error.statusCode == null || error.statusCode! >= 500)) {
        try {
          final savedLocally = await _repository.updateRegistration(
            patientId: widget.patientId,
            ownerUserId: UserSession.currentUserId,
            values: localAssignment,
          );
          if (savedLocally) {
            unawaited(SyncService.syncPending());
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(_t(
                      'Assignment saved on this device. Doctor access starts after synchronization succeeds.')),
                ),
              );
            }
            await _load(refresh: true);
            return;
          }
        } on Exception {
          // Show the original server or connectivity error below.
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_t(error.message))));
      }
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_t('Could not save the Doctor assignment.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _assigningDoctor = false);
    }
  }

  List<Map<String, dynamic>> _mergeRows(
      dynamic serverRows, List<Map<String, Object?>> localRows,
      {required String idKey}) {
    final merged = <String, Map<String, dynamic>>{};
    if (serverRows is List) {
      for (final raw in serverRows.whereType<Map>()) {
        final row = Map<String, dynamic>.from(raw);
        final id = row[idKey]?.toString();
        if (id != null) merged[id] = row;
      }
    }
    for (final raw in localRows) {
      final row = Map<String, dynamic>.from(raw);
      final id = row[idKey]?.toString();
      if (id != null &&
          (row['sync_status'] == 'pending' || !merged.containsKey(id))) {
        merged[id] = row;
      }
    }
    final rows = merged.values.toList();
    rows.sort((a, b) =>
        (b['visit_date'] ?? b['created_at'] ?? b['assessed_at'] ?? '')
            .toString()
            .compareTo(
                (a['visit_date'] ?? a['created_at'] ?? a['assessed_at'] ?? '')
                    .toString()));
    return rows;
  }

  String _patientName(Map<String, dynamic> patient) {
    final name = patient['name']?.toString().trim() ?? '';
    final id = widget.patientId.trim();
    final uuid = RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');
    if (name.isNotEmpty && name != id && !uuid.hasMatch(name)) return name;
    final email = patient['email']?.toString().trim() ?? '';
    if (email.isNotEmpty) return email;
    return _t('Patient');
  }

  List<Map<String, dynamic>> _records(String key) =>
      (_patient?[key] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();

  String _display(dynamic value, {String? fallback}) =>
      value == null || value.toString().trim().isEmpty
          ? _t(fallback ?? 'Not recorded')
          : value.toString();

  String _row(String label, dynamic value) =>
      '${_t(label)}: ${_display(value)}';

  List<String> _ancVisitDetails(Map<String, dynamic> visit) {
    final details = <String>[];
    void add(String label, dynamic value, {String unit = ''}) {
      if (value == null || value.toString().trim().isEmpty) return;
      details.add(_row(label, '$value$unit'));
    }

    if (visit['systolic_bp'] != null && visit['diastolic_bp'] != null) {
      add('Blood pressure', '${visit['systolic_bp']}/${visit['diastolic_bp']}',
          unit: ' mmHg');
    }
    add('Visit Number', visit['visit_number']);
    add('Gestational Age', visit['gestational_age_weeks'], unit: ' weeks');
    add('Maternal Heart Rate', visit['maternal_heart_rate'], unit: ' bpm');
    add('Fetal Heart Rate', visit['fetal_heart_rate'], unit: ' bpm');
    add('Weight', visit['weight'], unit: ' kg');
    add('Temperature', visit['temperature'], unit: ' °C');
    add('Hemoglobin', visit['hemoglobin'], unit: ' g/dL');
    add('Urine Protein', visit['urine_protein']);
    final glucose = visit['blood_glucose'];
    if (glucose != null) {
      final type = visit['blood_glucose_type'];
      add('Blood Glucose', '$glucose${type == null ? '' : ' ($type)'}',
          unit: ' mg/dL');
    }

    final rawSymptoms = visit['symptoms'];
    if (rawSymptoms != null && rawSymptoms.toString().trim().isNotEmpty) {
      dynamic decoded = rawSymptoms;
      if (rawSymptoms is String) {
        try {
          decoded = jsonDecode(rawSymptoms);
        } on FormatException {
          decoded = rawSymptoms;
        }
      }
      final symptoms = decoded is List
          ? decoded.map((item) => item.toString()).join(', ')
          : decoded.toString();
      add('Symptoms', symptoms);
    }

    const warningSigns = <String, String>{
      'decreased_fetal_movement': 'Decreased Fetal Movement',
      'severe_headache_blurred_vision': 'Severe Headache or Blurred Vision',
      'epigastric_ruq_pain': 'Epigastric or RUQ Pain',
      'vaginal_bleeding': 'Vaginal Bleeding',
      'fluid_leakage': 'Fluid Leakage',
    };
    for (final entry in warningSigns.entries) {
      final value = visit[entry.key];
      if (value == null) continue;
      final isPresent = value == true || value == 1 || value == '1';
      add(entry.value, isPresent ? 'Yes' : 'No');
    }
    add('Clinical Notes', visit['notes']);
    return details;
  }

  Future<void> _editPatient(Map<String, dynamic> patient) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PatientInformationEditScreen(
          patientId: widget.patientId, patient: patient),
    ));
    if (changed == true) await _load(refresh: true);
  }

  Future<void> _editPregnancy(Map<String, dynamic>? pregnancy) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PregnancyInformationEditScreen(
          patientId: widget.patientId, pregnancy: pregnancy),
    ));
    if (changed == true) await _load(refresh: true);
  }

  Future<void> _addAnc(
      Map<String, dynamic> patient, Map<String, dynamic> pregnancy) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => AncEntryScreen(
        patientId: widget.patientId,
        patientName: _patientName(patient),
        pregnancyId: pregnancy['id']?.toString(),
      ),
    ));
    if (changed == true) await _load(refresh: true);
  }

  Future<void> _runRiskAssessment() async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RiskAssessmentScreen(
            patientId: widget.patientId, repository: _repository)));
    if (mounted) await _load(refresh: true);
  }

  Map<String, dynamic> _savedAssessmentResult(Map<String, dynamic> record) {
    final rawRules = record['rules_applied'];
    List<dynamic> rules = const [];
    if (rawRules is List) {
      rules = rawRules;
    } else if (rawRules is String && rawRules.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawRules);
        if (decoded is List) rules = decoded;
      } on FormatException {
        rules = const [];
      }
    }
    return {
      'risk_level': record['risk_level'],
      'explanation': (record['risk_reason']?.toString() ?? '')
          .split(';')
          .where((text) => text.trim().isNotEmpty)
          .toList(),
      'recommendations': (record['recommendation']?.toString() ?? '')
          .split(';')
          .where((text) => text.trim().isNotEmpty)
          .toList(),
      'triggered_rules': rules,
      'persistence': 'saved',
      'assessment_status': 'complete',
    };
  }

  Future<void> _viewAssessment(Map<String, dynamic> assessment) async {
    final patient = _patient;
    if (patient == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RiskResultScreen(
              result: _savedAssessmentResult(assessment),
              patient: patient,
            )));
  }

  Future<void> _showAssessmentHistory(
      List<Map<String, dynamic>> assessments) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.7,
          child: ListView(
            padding: const EdgeInsets.all(AppMetrics.spaceL),
            children: [
              Text(_t('Risk Assessment History'),
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: AppMetrics.spaceM),
              for (final record in assessments)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.health_and_safety_outlined),
                    title: Text(_display(record['risk_level'])),
                    subtitle: Text(_display(record['assessed_at'])),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _viewAssessment(record);
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAncHistory(List<Map<String, dynamic>> visits) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.7,
          child: ListView(
            padding: const EdgeInsets.all(AppMetrics.spaceL),
            children: [
              Text(_t('ANC Visit History'),
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: AppMetrics.spaceM),
              for (final row in visits)
                Builder(builder: (context) {
                  final details = _ancVisitDetails(row);
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.medical_services_outlined),
                      title: Text(_display(row['visit_date'])),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final detail in details)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(detail),
                            ),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    final patient = _patient;
    final pregnancies = _records('pregnancies');
    final visits = _records('anc_visits');
    final assessments = _records('risk_assessments');
    final pregnancy = pregnancies.isEmpty ? null : pregnancies.first;
    final latestVisit = visits.isEmpty ? null : visits.first;
    final latestAssessment = assessments.isEmpty ? null : assessments.first;

    return Scaffold(
      appBar: AppBar(
        title: Text(_t('Patient Details')),
        actions: [
          IconButton(
            tooltip: _t('Refresh'),
            onPressed:
                _loading || _refreshing ? null : () => _load(refresh: true),
            icon: _refreshing
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : patient == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppMetrics.spaceL),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_loadError ??
                              _t('This patient record is not available on this device or server.')),
                          const SizedBox(height: AppMetrics.spaceM),
                          OutlinedButton.icon(
                            onPressed: () => _load(refresh: true),
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(_t('Retry')),
                          ),
                        ],
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: () => _load(refresh: true),
                    child: ListView(
                      padding: const EdgeInsets.all(AppMetrics.spaceL),
                      children: [
                        Text(_patientName(patient),
                            style: Theme.of(context).textTheme.headlineMedium),
                        if (_offline) ...[
                          const SizedBox(height: AppMetrics.spaceS),
                          Text(
                            _t('Showing locally saved information. Server refresh was unavailable.'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: AppMetrics.spaceM),
                        _interactiveCard(
                          title: 'Personal Information',
                          icon: Icons.person_outline_rounded,
                          summary: _t('View or edit patient details'),
                          onTap: () => _editPatient(patient),
                          values: [
                            _row('Age', patient['age']),
                            _row('Phone', patient['phone']),
                            _row('Email', patient['email']),
                            _row('Address', patient['address']),
                            _row('Preferred Language',
                                patient['preferred_language']),
                          ],
                          actions: [
                            _action(
                              label: 'Edit',
                              icon: Icons.edit_outlined,
                              onPressed: () => _editPatient(patient),
                            ),
                          ],
                        ),
                        if (UserSession.isAshaWorker)
                          _interactiveCard(
                            title: 'Doctor Assignment',
                            icon: Icons.medical_services_outlined,
                            summary: ((patient['assigned_doctor_id'] ??
                                            patient['assigned_doctor_email'])
                                        ?.toString()
                                        .trim()
                                        .isNotEmpty ??
                                    false)
                                ? _t('A Doctor is assigned to this patient.')
                                : _t('No Doctor is assigned to this patient.'),
                            onTap: null,
                            values: const [],
                            actions: [
                              _action(
                                label: _assigningDoctor
                                    ? 'Saving...'
                                    : 'Assign or Reassign Doctor',
                                icon: Icons.person_add_alt_1_rounded,
                                onPressed:
                                    _assigningDoctor ? null : _assignDoctor,
                              ),
                            ],
                          ),
                        _interactiveCard(
                          title: 'Pregnancy Information',
                          icon: Icons.pregnant_woman_outlined,
                          summary: pregnancy == null
                              ? _t('No pregnancy record is available.')
                              : _row(
                                  'Gestational Age',
                                  pregnancy['gestational_age_weeks'] == null
                                      ? null
                                      : '${pregnancy['gestational_age_weeks']} weeks'),
                          onTap: () => _editPregnancy(pregnancy),
                          values: pregnancy == null
                              ? const []
                              : [
                                  _row('LMP', pregnancy['lmp']),
                                  _row('EDD', pregnancy['edd']),
                                  _row('Pregnancy Type',
                                      pregnancy['pregnancy_type']),
                                  _row('Gravidity', pregnancy['gravidity']),
                                  _row('Parity', pregnancy['parity']),
                                  _row(
                                      'Previous Preeclampsia',
                                      _yesNo(
                                          pregnancy['previous_preeclampsia'])),
                                  _row(
                                      'Previous Gestational Diabetes',
                                      _yesNo(pregnancy[
                                          'previous_gestational_diabetes'])),
                                  _row('Previous C-Section',
                                      _yesNo(pregnancy['previous_c_section'])),
                                ],
                          actions: [
                            _action(
                              label: pregnancy == null
                                  ? 'Add Pregnancy Information'
                                  : 'Edit',
                              icon: pregnancy == null
                                  ? Icons.add_circle_outline_rounded
                                  : Icons.edit_outlined,
                              onPressed: () => _editPregnancy(pregnancy),
                            ),
                          ],
                        ),
                        _interactiveCard(
                          title: 'Latest ANC Visit',
                          icon: Icons.medical_services_outlined,
                          summary: latestVisit == null
                              ? _t('No ANC visit has been recorded.')
                              : _row('Visit Date', latestVisit['visit_date']),
                          onTap: visits.isEmpty
                              ? null
                              : () => _showAncHistory(visits),
                          values: latestVisit == null
                              ? const []
                              : [
                                  _row(
                                      'Blood pressure',
                                      latestVisit['systolic_bp'] == null ||
                                              latestVisit['diastolic_bp'] ==
                                                  null
                                          ? null
                                          : '${latestVisit['systolic_bp']}/${latestVisit['diastolic_bp']} mmHg'),
                                  _row(
                                      'Weight',
                                      latestVisit['weight'] == null
                                          ? null
                                          : '${latestVisit['weight']} kg'),
                                  _row(
                                      'Hemoglobin',
                                      latestVisit['hemoglobin'] == null
                                          ? null
                                          : '${latestVisit['hemoglobin']} g/dL'),
                                  _row('Clinical Notes', latestVisit['notes']),
                                ],
                          actions: [
                            if (visits.isNotEmpty)
                              _action(
                                  label: 'View History',
                                  icon: Icons.history_rounded,
                                  onPressed: () => _showAncHistory(visits)),
                            if (UserSession.canRecordAnc && pregnancy != null)
                              _action(
                                  label: 'Add ANC Visit',
                                  icon: Icons.add_circle_outline_rounded,
                                  onPressed: () => _addAnc(patient, pregnancy)),
                            if (UserSession.canRecordAnc && pregnancy == null)
                              Text(_t(
                                  'Add pregnancy information before recording an ANC visit.')),
                          ],
                        ),
                        _interactiveCard(
                          title: 'Risk Assessment',
                          icon: Icons.health_and_safety_outlined,
                          summary: latestAssessment == null
                              ? _t('No saved assessment is available.')
                              : '${_row('Category', latestAssessment['risk_level'])} · ${_row('Assessed', latestAssessment['assessed_at'])}',
                          onTap: latestAssessment == null
                              ? (!UserSession.isPatient &&
                                      pregnancy != null &&
                                      visits.isNotEmpty
                                  ? _runRiskAssessment
                                  : null)
                              : () => _viewAssessment(latestAssessment),
                          values: [
                            if (pregnancy == null)
                              _t('Pregnancy information is required for risk assessment.'),
                            if (visits.isEmpty)
                              _t('An ANC visit with measured values is required for risk assessment.'),
                          ],
                          actions: [
                            if (latestAssessment != null)
                              _action(
                                  label: 'View Latest Result',
                                  icon: Icons.open_in_new_rounded,
                                  onPressed: () =>
                                      _viewAssessment(latestAssessment)),
                            if (assessments.length > 1)
                              _action(
                                  label: 'Assessment History',
                                  icon: Icons.history_rounded,
                                  onPressed: () =>
                                      _showAssessmentHistory(assessments)),
                            if (!UserSession.isPatient)
                              _action(
                                  label: 'Run Risk Assessment',
                                  icon: Icons.health_and_safety_outlined,
                                  onPressed:
                                      pregnancy != null && visits.isNotEmpty
                                          ? _runRiskAssessment
                                          : null),
                          ],
                        ),
                        const SizedBox(height: AppMetrics.spaceM),
                        Text(
                          _t('Clinical decision support does not replace assessment by a qualified healthcare professional.'),
                          style: Theme.of(context).textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }

  dynamic _yesNo(dynamic value) {
    final isTrue = value == true || value == 1 || value == '1';
    return _t(isTrue ? 'Yes' : 'No');
  }

  Widget _action(
          {required String label,
          required IconData icon,
          required VoidCallback? onPressed}) =>
      OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(_t(label)),
      );

  Widget _interactiveCard({
    required String title,
    required IconData icon,
    required String summary,
    required VoidCallback? onTap,
    required List<String> values,
    required List<Widget> actions,
  }) =>
      Card(
        margin: const EdgeInsets.only(bottom: AppMetrics.spaceM),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
                child: Padding(
                  padding: const EdgeInsets.all(AppMetrics.spaceM),
                  child: Row(
                    children: [
                      Icon(icon, color: AppColors.primary),
                      const SizedBox(width: AppMetrics.spaceM),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_t(title),
                                style: Theme.of(context).textTheme.titleLarge),
                            const SizedBox(height: 3),
                            Text(summary,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ],
                        ),
                      ),
                      Icon(
                        onTap == null
                            ? Icons.chevron_right_rounded
                            : Icons.arrow_forward_ios_rounded,
                        size: 18,
                        color: AppColors.greyText,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (values.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppMetrics.spaceM, 0, AppMetrics.spaceM, AppMetrics.spaceS),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: values
                      .map((value) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(value,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ))
                      .toList(),
                ),
              ),
            if (actions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppMetrics.spaceS, 0, AppMetrics.spaceS, AppMetrics.spaceS),
                child: Wrap(
                  spacing: AppMetrics.spaceS,
                  runSpacing: AppMetrics.spaceS,
                  children: actions,
                ),
              ),
          ],
        ),
      );
}
