import 'package:flutter/material.dart';
import '../localization/app_language.dart';

import '../data/patient_repository.dart';
import '../services/auth_api.dart';
import '../session/user_session.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/logout_helper.dart';
import '../widgets/bottom_navigation.dart';
import 'patient_registration_screen.dart';

/// Patient home reads only the authenticated account's linked cloud record
/// or a local record saved under the same verified email.
class PatientDashboardScreen extends StatefulWidget {
  const PatientDashboardScreen({super.key});

  @override
  State<PatientDashboardScreen> createState() => _PatientDashboardScreenState();
}

class _PatientDashboardScreenState extends State<PatientDashboardScreen> {
  final _repository = PatientRepository();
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
        UserSession.currentPatientId = patient['id']?.toString();
      }
    } on AuthApiException {
      serverUnavailable = true;
    }

    if (patient == null) {
      Map<String, Object?>? local;
      final id = UserSession.currentPatientId;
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
    }

    if (!mounted) return;
    setState(() {
      _patient = patient;
      _serverUnavailable = serverUnavailable;
      _loading = false;
    });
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
        .toList();
    final assessments = (patient['risk_assessments'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final pregnancy = pregnancies.isEmpty ? null : pregnancies.first;
    final visit = visits.isEmpty ? null : visits.first;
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
          _sectionCard(
              context,
              'Latest ANC Visit',
              visit == null
                  ? ['No ANC visit has been recorded yet.']
                  : [
                      _row(context, 'Visit date', visit['visit_date']),
                      _row(
                          context,
                          'Blood pressure',
                          visit['systolic_bp'] == null ||
                                  visit['diastolic_bp'] == null
                              ? null
                              : '${visit['systolic_bp']}/${visit['diastolic_bp']} mmHg'),
                      _row(
                          context,
                          'Gestational age',
                          visit['gestational_age_weeks'] == null
                              ? null
                              : '${visit['gestational_age_weeks']} ${AppLanguage.instance.translate('weeks')}'),
                    ]),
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
