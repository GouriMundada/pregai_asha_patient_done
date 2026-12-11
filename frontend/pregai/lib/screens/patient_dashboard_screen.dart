import 'dart:convert';

import 'package:flutter/material.dart';
import '../localization/app_language.dart';

import '../data/patient_repository.dart';
import '../models/patient.dart';
import '../services/auth_api.dart';
import '../session/user_session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/logout_helper.dart';
import '../widgets/bottom_navigation.dart';
import 'patient_registration_screen.dart';
import 'personalized_diet_plan_screen.dart';

/// Patient home reads only the authenticated account's linked cloud record
/// or a local record saved under the same verified email.
class PatientDashboardScreen extends StatefulWidget {
  final PatientRepository? repository;

  const PatientDashboardScreen({super.key, this.repository});

  @override
  State<PatientDashboardScreen> createState() => _PatientDashboardScreenState();
}

class _PatientDashboardScreenState extends State<PatientDashboardScreen> {
  late final PatientRepository _repository =
      widget.repository ?? PatientRepository();
  Map<String, dynamic>? _patient;
  bool _loading = true;
  bool _serverUnavailable = false;

  @override
  void initState() {
    super.initState();
    _loadPatient();
  }

  Future<void> _loadPatient() async {
    Map<String, dynamic>? patient;
    var serverUnavailable = false;
    try {
      patient = await AuthApi.getMyPatient();
      if (patient != null) {
        final patientId = patient['id']?.toString();
        UserSession.currentPatientId = patientId;
        if (patientId != null && patientId.isNotEmpty) {
          try {
            final localVisits = await _repository.getAncVisits(patientId);
            patient['anc_visits'] = _mergeVisits(
              patient['anc_visits'],
              localVisits,
              patientId: patientId,
            );
          } on Object {
            // Preserve the patient-scoped server response if local storage is
            // unavailable; never broaden the lookup beyond this patient ID.
          }
        }
      }
    } on AuthApiException {
      serverUnavailable = true;
    }

    if (patient == null) {
      Map<String, Object?>? local;
      final id = UserSession.currentPatientId;
      try {
        if (id != null) {
          local = await _repository.getRegistration(id,
              ownerUserId: UserSession.currentUserId);
        }
        local ??= await _repository.getRegistrationByEmail(
            UserSession.currentUserEmail,
            ownerUserId: UserSession.currentUserId);
        if (local != null) {
          final patientId = local['record_uuid'].toString();
          UserSession.currentPatientId = patientId;
          patient = Map<String, dynamic>.from(local)..['id'] = patientId;
          patient['pregnancies'] = await _repository.getPregnancies(patientId);
          patient['anc_visits'] = await _repository.getAncVisits(patientId);
          patient['risk_assessments'] = const <Map<String, dynamic>>[];
        }
      } on Object {
        // Keep the account empty state usable when local storage is unavailable.
        patient = null;
      }
    }

    if (!mounted) return;
    setState(() {
      _patient = patient;
      _serverUnavailable = serverUnavailable;
      _loading = false;
    });
  }

  List<Map<String, dynamic>> _mergeVisits(
    dynamic serverRows,
    List<Map<String, Object?>> localRows, {
    required String patientId,
  }) {
    final merged = <String, Map<String, dynamic>>{};
    final serverRowsWithoutIds = <Map<String, dynamic>>[];
    if (serverRows is List) {
      for (final raw in serverRows.whereType<Map>()) {
        final row = Map<String, dynamic>.from(raw);
        final id = row['id']?.toString();
        if (id == null || id.isEmpty) {
          serverRowsWithoutIds.add(row);
        } else {
          merged[id] = row;
        }
      }
    }
    for (final raw in localRows) {
      final row = Map<String, dynamic>.from(raw);
      if (row['patient_id']?.toString() != patientId) continue;
      final id = row['id']?.toString();
      if (id != null &&
          id.isNotEmpty &&
          (row['sync_status'] == 'pending' || !merged.containsKey(id))) {
        merged[id] = row;
      }
    }
    final visits = [...merged.values, ...serverRowsWithoutIds]
      ..sort(_compareVisits);
    return visits;
  }

  Future<void> _createRecord() async {
    await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const PatientRegistrationScreen()));
    if (mounted) {
      setState(() => _loading = true);
      await _loadPatient();
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLanguage.instance.translate('Patient Dashboard')),
        actions: [
          IconButton(
              tooltip: AppLanguage.instance.translate("Log out"),
              onPressed: () => confirmLogout(context),
              icon: const Icon(Icons.logout_rounded))
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _patient == null
                ? _emptyState(context)
                : _recordView(context, _patient!),
      ),
      bottomNavigationBar: AppBottomNavigation(
        currentIndex: 0,
        onTap: (index) => handleTabTap(context, index, 0),
      ),
    );
  }

  Widget _emptyState(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppMetrics.spaceXL),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.folder_open_outlined,
                size: 56, color: AppColors.primary),
            const SizedBox(height: AppMetrics.spaceM),
            Text(
                AppLanguage.instance.translate(
                    'No health record is linked to this account yet.'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppMetrics.spaceS),
            Text(
              AppLanguage.instance.translate(_serverUnavailable
                  ? 'Your records saved on this device remain available. Connect to the PregAI server or ask an ASHA Worker to link your record using this verified email.'
                  : 'Create your own health record or ask an ASHA Worker to link a record using this verified email.'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: AppMetrics.spaceL),
            AppButton(
                label:
                    AppLanguage.instance.translate("Create My Health Record"),
                icon: Icons.add_circle_outline,
                onPressed: _createRecord),
          ]),
        ),
      );

  Widget _recordView(BuildContext context, Map<String, dynamic> patient) {
    final pregnancies = (patient['pregnancies'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final visits = (patient['anc_visits'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList()
      ..sort(_compareVisits);
    final assessments = (patient['risk_assessments'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final pregnancy = pregnancies.isEmpty ? null : pregnancies.first;
    final assessment = assessments.isEmpty ? null : assessments.first;

    return RefreshIndicator(
      onRefresh: _loadPatient,
      child: ListView(
        padding: const EdgeInsets.all(AppMetrics.spaceL),
        children: [
          _sectionCard(context, 'My Profile', [
            _row(context, 'Name', patient['name']),
            _row(context, 'Age', patient['age']),
            _row(context, 'Phone', patient['phone']),
            _row(context, 'Address', patient['address']),
            _row(context, 'Preferred language', patient['preferred_language']),
          ]),
          const SizedBox(height: AppMetrics.spaceM),
          _sectionCard(
              context,
              'Pregnancy Information',
              pregnancy == null
                  ? ['No pregnancy record is saved yet.']
                  : [
                      _row(context, 'LMP', pregnancy['lmp']),
                      _row(
                          context,
                          'Gestational age',
                          pregnancy['gestational_age_weeks'] == null
                              ? null
                              : '${pregnancy['gestational_age_weeks']} ${AppLanguage.instance.translate('weeks')}'),
                      _row(context, 'EDD', pregnancy['edd']),
                      _row(context, 'Pregnancy type',
                          pregnancy['pregnancy_type']),
                    ]),
          const SizedBox(height: AppMetrics.spaceM),
          _dietPlanCard(context, patient, pregnancy),
          const SizedBox(height: AppMetrics.spaceM),
          _healthRecordsCard(context, visits),
          const SizedBox(height: AppMetrics.spaceM),
          _sectionCard(
              context,
              'Risk Assessment',
              assessment == null
                  ? ['No saved risk assessment is available.']
                  : [
                      _row(context, 'Most recent category',
                          assessment['risk_level']),
                      _row(context, 'Assessed at', assessment['assessed_at'])
                    ]),
          const SizedBox(height: AppMetrics.spaceM),
          if (_serverUnavailable)
            Text(
                AppLanguage.instance.translate(
                    'Showing records saved on this device. Cloud data could not be refreshed.'),
                style: Theme.of(context).textTheme.bodySmall),
          Text(
              AppLanguage.instance.translate(
                  'Risk information supports, and does not replace, care from a qualified health professional.'),
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center),
        ],
      ),
    );
  }

  Widget _dietPlanCard(BuildContext context, Map<String, dynamic> patient,
      Map<String, dynamic>? pregnancy) {
    final selectedPatient = _toDietPatient(patient, pregnancy);
    return Card(
      child: ListTile(
        leading:
            const Icon(Icons.restaurant_menu_rounded, color: AppColors.primary),
        title: Text(AppLanguage.instance.translate('My Personalized Diet Plan'),
            style: Theme.of(context).textTheme.titleLarge),
        subtitle: Text(AppLanguage.instance.translate(
            'View pregnancy nutrition guidance and edit your food preferences.')),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) =>
                  PersonalizedDietPlanScreen(patient: selectedPatient)));
          if (mounted) setState(() {});
        },
      ),
    );
  }

  Patient _toDietPatient(
      Map<String, dynamic> row, Map<String, dynamic>? pregnancy) {
    final rawType = pregnancy?['pregnancy_type']?.toString() ?? 'singleton';
    return Patient(
      id: row['id'].toString(),
      name: row['name']?.toString() ?? 'Patient',
      age: (row['age'] as num?)?.toInt() ?? 0,
      phone: row['phone']?.toString() ?? '',
      address: row['address']?.toString() ?? '',
      preferredLanguage: row['preferred_language']?.toString() ?? 'English',
      gravidity: (pregnancy?['gravidity'] as num?)?.toInt() ?? 1,
      parity: (pregnancy?['parity'] as num?)?.toInt() ?? 0,
      pregnancyType: rawType.toLowerCase().contains('twin')
          ? PregnancyType.twinsOrMore
          : PregnancyType.singleton,
      previousPreeclampsia: pregnancy?['previous_preeclampsia'] == true ||
          pregnancy?['previous_preeclampsia'] == 1,
      previousGestationalDiabetes:
          pregnancy?['previous_gestational_diabetes'] == true ||
              pregnancy?['previous_gestational_diabetes'] == 1,
      previousCSection: pregnancy?['previous_c_section'] == true ||
          pregnancy?['previous_c_section'] == 1,
      lmp: pregnancy?['lmp']?.toString() ?? '',
      gestationalAge:
          (pregnancy?['gestational_age_weeks'] as num?)?.toInt() ?? 0,
      edd: pregnancy?['edd']?.toString() ?? '',
      lastAncVisit: 'Not recorded',
      systolicBP: 0,
      diastolicBP: 0,
      weight: 0,
      hemoglobin: 0,
      bloodGlucose: 0,
      riskLevel: RiskLevel.low,
    );
  }

  Widget _healthRecordsCard(
      BuildContext context, List<Map<String, dynamic>> visits) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppMetrics.spaceM),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(AppLanguage.instance.translate('My Health Records'),
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppMetrics.spaceS),
            if (visits.isEmpty)
              Text(
                AppLanguage.instance
                    .translate('No health records have been saved yet.'),
                style: Theme.of(context).textTheme.bodyMedium,
              )
            else
              ...visits.indexed.expand((entry) {
                final index = entry.$1;
                final visit = entry.$2;
                return [
                  if (index > 0) const Divider(height: AppMetrics.spaceL),
                  _ancVisitRecord(context, visit, index),
                ];
              }),
          ],
        ),
      ),
    );
  }

  Widget _ancVisitRecord(
      BuildContext context, Map<String, dynamic> visit, int index) {
    final visitNumber = visit['visit_number'] ?? index + 1;
    final rows = <String>[];
    void addRow(String label, dynamic value) {
      final formatted = _clinicalText(value);
      if (formatted != null && formatted.isNotEmpty) {
        rows.add(_row(context, label, formatted));
      }
    }

    addRow('Visit date', visit['visit_date']);
    final gestationalAge = visit['gestational_age_weeks'];
    if (gestationalAge != null) {
      addRow('Gestational age',
          '$gestationalAge ${AppLanguage.instance.translate('weeks')}');
    }
    final systolic = visit['systolic_bp'];
    final diastolic = visit['diastolic_bp'];
    if (systolic != null && diastolic != null) {
      addRow('Blood pressure', '$systolic/$diastolic mmHg');
    }
    if (visit['maternal_heart_rate'] != null) {
      addRow('Maternal Heart Rate (bpm)', visit['maternal_heart_rate']);
    }
    if (visit['fetal_heart_rate'] != null) {
      addRow('Fetal Heart Rate (bpm)', visit['fetal_heart_rate']);
    }
    if (visit['weight'] != null) addRow('Weight (kg)', visit['weight']);
    if (visit['temperature'] != null) {
      addRow('Temperature (°C)', visit['temperature']);
    }
    if (visit['hemoglobin'] != null) {
      addRow('Hemoglobin (g/dL)', visit['hemoglobin']);
    }
    addRow('Urine Protein', visit['urine_protein']);
    final glucose = visit['blood_glucose'];
    if (glucose != null) {
      final type = _clinicalText(visit['blood_glucose_type']);
      addRow('Blood Glucose (mg/dL)',
          type == null || type.isEmpty ? glucose : '$glucose ($type)');
    }
    addRow('Symptoms', visit['symptoms']);
    for (final entry in const {
      'decreased_fetal_movement': 'Decreased Fetal Movement',
      'severe_headache_blurred_vision': 'Severe Headache/Blurred Vision',
      'epigastric_ruq_pain': 'Epigastric/RUQ Pain',
      'vaginal_bleeding': 'Vaginal Bleeding',
      'fluid_leakage': 'Fluid Leakage',
    }.entries) {
      if (_isPositive(visit[entry.key])) addRow(entry.value, 'Yes');
    }
    addRow('Clinical Notes', visit['notes']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${AppLanguage.instance.translate('ANC Visit')} $visitNumber',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: AppMetrics.spaceS),
        ...rows.map((row) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(row, style: Theme.of(context).textTheme.bodyMedium),
            )),
      ],
    );
  }

  int _compareVisits(Map<String, dynamic> left, Map<String, dynamic> right) {
    final byVisitDate = _recordDate(right['visit_date'])
        .compareTo(_recordDate(left['visit_date']));
    if (byVisitDate != 0) return byVisitDate;
    return _recordDate(right['created_at'])
        .compareTo(_recordDate(left['created_at']));
  }

  DateTime _recordDate(dynamic value) {
    if (value is DateTime) return value;
    if (value is String) {
      return DateTime.tryParse(value) ?? DateTime.fromMillisecondsSinceEpoch(0);
    }
    return DateTime.fromMillisecondsSinceEpoch(0);
  }

  String? _clinicalText(dynamic value) {
    if (value == null) return null;
    if (value is List) return value.map((item) => item.toString()).join(', ');
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is List) {
          return decoded.map((item) => item.toString()).join(', ');
        }
      } on FormatException {
        // Older records store symptoms as plain text rather than JSON.
      }
      return trimmed;
    }
    if (value is bool) return value ? 'Yes' : 'No';
    return value.toString();
  }

  bool _isPositive(dynamic value) =>
      value == true || value == 1 || value?.toString().toLowerCase() == 'true';

  Widget _sectionCard(BuildContext context, String title, List<String> rows) =>
      Card(
        child: Padding(
          padding: const EdgeInsets.all(AppMetrics.spaceM),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(AppLanguage.instance.translate(title),
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: AppMetrics.spaceS),
            ...rows.map((row) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child:
                    Text(row, style: Theme.of(context).textTheme.bodyMedium))),
          ]),
        ),
      );

  String _row(BuildContext context, String label, dynamic value) {
    final localizedLabel = AppLanguage.instance.translate(label);
    final valueText = value?.toString().trim() ?? '';
    final localizedValue =
        AppLanguage.instance.localizedKeys.contains(valueText)
            ? AppLanguage.instance.translate(valueText)
            : valueText;
    return '$localizedLabel: ${localizedValue.isEmpty ? AppLanguage.instance.translate('Not recorded') : localizedValue}';
  }
}
