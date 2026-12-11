import 'package:flutter/material.dart';
import '../data/patient_repository.dart';
import '../localization/app_language.dart';
import '../services/auth_api.dart';
import '../services/sync_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/bottom_navigation.dart';
import 'risk_result_screen.dart';

class RiskAssessmentScreen extends StatefulWidget {
  final String? patientId;
  final PatientRepository? repository;
  const RiskAssessmentScreen({super.key, this.patientId, this.repository});

  @override
  State<RiskAssessmentScreen> createState() => _RiskAssessmentScreenState();
}

class _RiskAssessmentScreenState extends State<RiskAssessmentScreen> {
  List<Map<String, dynamic>> _patients = [];
  Map<String, dynamic>? _selected;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  late final PatientRepository _repository =
      widget.repository ?? PatientRepository();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final rows = await AuthApi.getPatients();
      Map<String, dynamic>? selected;
      if (widget.patientId != null) {
        final matches = rows
            .where((row) => row['id']?.toString() == widget.patientId)
            .toList();
        selected = matches.isEmpty ? null : matches.first;
        selected ??= await AuthApi.getPatient(widget.patientId!);
      } else if (rows.isNotEmpty) {
        selected = rows.first;
      }
      if (mounted) {
        setState(() {
          _patients = rows;
          _selected = selected;
          _loading = false;
        });
      }
    } on AuthApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = AppLanguage.instance.translate(e.message);
          _loading = false;
        });
      }
    }
  }

  Future<void> _assess() async {
    final selectedPatient = _selected;

    if (selectedPatient == null || selectedPatient['id'] == null) {
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final patientId = selectedPatient['id'].toString();

      var patientDetails = <String, dynamic>{};
      AuthApiException? patientLoadError;
      try {
        patientDetails = await AuthApi.getPatient(patientId);
      } on AuthApiException catch (error) {
        patientLoadError = error;
      }
      final serverPregnancyId = _firstRecordId(patientDetails['pregnancies']);
      String? currentPregnancyId = serverPregnancyId;
      List<Map<String, Object?>> localVisits = const [];
      try {
        final localPregnancies = await _repository.getPregnancies(patientId);
        currentPregnancyId ??= _firstRecordId(localPregnancies);
        localVisits = await _repository.getAncVisits(patientId);
      } on Object {
        // Server assessment remains available when this device's SQLite store
        // cannot be read.
      }

      if (currentPregnancyId != null) {
        var serverVisitIds = _recordIds(patientDetails['anc_visits']);
        var pendingVisits = _pendingVisits(
          localVisits,
          patientId: patientId,
          pregnancyId: currentPregnancyId,
          serverVisitIds: serverVisitIds,
        );
        if (pendingVisits.isNotEmpty) {
          // Try the existing identity-bound outbox before assessing. This only
          // uploads already-saved records through the authorized ANC endpoint.
          await SyncService.syncPending();
          try {
            patientDetails = await AuthApi.getPatient(patientId);
            patientLoadError = null;
          } on AuthApiException catch (error) {
            // Keep the pending-sync explanation below when the visit did not
            // reach the server.
            patientLoadError = error;
          }
          try {
            localVisits = await _repository.getAncVisits(patientId);
          } on Object {
            // Use the snapshot captured before the sync attempt.
          }
          serverVisitIds = _recordIds(patientDetails['anc_visits']);
          pendingVisits = _pendingVisits(
            localVisits,
            patientId: patientId,
            pregnancyId: currentPregnancyId,
            serverVisitIds: serverVisitIds,
          );
          if (pendingVisits.isNotEmpty) {
            if (mounted) {
              setState(() => _error = AppLanguage.instance.translate(
                  'An ANC visit for this pregnancy is saved on this device but is still pending sync. Reconnect or retry synchronization before running Risk Assessment.'));
            }
            return;
          }
        }
      }

      if (patientLoadError != null) throw patientLoadError;

      final result = await AuthApi.assessRisk(patientId);

      if (!mounted) return;

      patientDetails = await AuthApi.getPatient(patientId);

      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RiskResultScreen(
            result: result,
            patient: patientDetails,
          ),
        ),
      );
    } on AuthApiException catch (e) {
      if (mounted) {
        setState(() => _error = AppLanguage.instance.translate(e.message));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  String? _firstRecordId(dynamic rows) {
    if (rows is! List || rows.isEmpty || rows.first is! Map) return null;
    final id = (rows.first as Map)['id']?.toString();
    return id == null || id.isEmpty ? null : id;
  }

  Set<String> _recordIds(dynamic rows) {
    if (rows is! List) return <String>{};
    return rows
        .whereType<Map>()
        .map((row) => row['id']?.toString() ?? '')
        .where((id) => id.isNotEmpty)
        .toSet();
  }

  List<Map<String, Object?>> _pendingVisits(
    List<Map<String, Object?>> rows, {
    required String patientId,
    required String pregnancyId,
    required Set<String> serverVisitIds,
  }) =>
      rows.where((row) {
        final id = row['id']?.toString();
        return row['patient_id']?.toString() == patientId &&
            row['pregnancy_id']?.toString() == pregnancyId &&
            row['sync_status'] != 'synced' &&
            (id == null || !serverVisitIds.contains(id));
      }).toList();

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(AppLanguage.instance.translate('Risk Assessment'))),
      body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(AppMetrics.spaceL),
                  children: [
                      Text(
                          AppLanguage.instance.translate(
                              'Assessment uses saved pregnancy and ANC information. Missing measurements are reported as incomplete.'),
                          style: Theme.of(context).textTheme.bodyMedium),
                      const SizedBox(height: AppMetrics.spaceL),
                      if (widget.patientId == null) ...[
                        Text(AppLanguage.instance.translate('Select Patient'),
                            style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: AppMetrics.spaceS),
                        if (_patients.isEmpty)
                          Text(AppLanguage.instance.translate(
                              'No accessible patient records are available.')),
                        RadioGroup<String>(
                          groupValue: _selected?['id']?.toString(),
                          onChanged: (id) {
                            if (id == null) return;
                            setState(() => _selected = _patients
                                .firstWhere((p) => p['id'].toString() == id));
                          },
                          child: Column(
                            children: _patients
                                .map((patient) => RadioListTile<String>(
                                      value: patient['id'].toString(),
                                      title: Text(patient['name']?.toString() ??
                                          'Patient'),
                                      subtitle: Text(
                                          'Age ${patient['age'] ?? 'not recorded'}'),
                                    ))
                                .toList(),
                          ),
                        ),
                      ] else if (_selected != null)
                        Card(
                            child: ListTile(
                                title: Text(_selected!['name']?.toString() ??
                                    AppLanguage.instance.translate('Patient')),
                                subtitle: Text(
                                    '${AppLanguage.instance.translate('Age')} ${_selected!['age'] ?? AppLanguage.instance.translate('not recorded')}'))),
                      if (_error != null)
                        Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(_error!,
                                style:
                                    const TextStyle(color: AppColors.danger))),
                      const SizedBox(height: AppMetrics.spaceM),
                      AppButton(
                          label: AppLanguage.instance
                              .translate("Assess Saved Information"),
                          icon: Icons.health_and_safety_outlined,
                          isLoading: _busy,
                          onPressed: _selected == null ? null : _assess),
                      const SizedBox(height: AppMetrics.spaceM),
                      Text(
                          AppLanguage.instance.translate(
                              'This rule-based decision support does not replace care from a qualified health professional. Seek urgent care for danger signs.'),
                          style: Theme.of(context).textTheme.bodySmall),
                    ])),
      bottomNavigationBar: widget.patientId == null
          ? AppBottomNavigation(
              currentIndex: 2,
              onTap: (index) => handleTabTap(context, index, 2))
          : null,
    );
  }
}
