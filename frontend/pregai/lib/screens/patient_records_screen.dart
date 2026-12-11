import 'dart:async';

import 'package:flutter/material.dart';
import '../localization/app_language.dart';

import '../data/patient_repository.dart';
import '../services/auth_api.dart';
import '../services/sync_service.dart';
import '../session/user_session.dart';
import '../theme/app_theme.dart';
import '../widgets/bottom_navigation.dart';
import 'patient_details_screen.dart';

class PatientRecordsScreen extends StatefulWidget {
  final PatientRepository? repository;

  const PatientRecordsScreen({super.key, this.repository});

  @override
  State<PatientRecordsScreen> createState() => _PatientRecordsScreenState();
}

class _PatientRecordsScreenState extends State<PatientRecordsScreen> {
  String _query = '';
  bool _loading = true;
  bool _offline = false;
  bool _showingLocalRecords = false;
  String? _loadError;
  List<Map<String, dynamic>> _patients = [];
  StreamSubscription<void>? _syncSubscription;

  PatientRepository get _repository => widget.repository ?? PatientRepository();

  @override
  void initState() {
    super.initState();
    _syncSubscription = SyncService.syncEvents.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _syncSubscription?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    List<Map<String, dynamic>> patients = [];
    List<Map<String, dynamic>> localPatients = [];
    var offline = false;
    var showingLocalRecords = false;
    String? loadError;
    try {
      patients = await AuthApi.getPatients();
    } on AuthApiException catch (error) {
      // A transient server/database failure (including the backend's 503
      // "Unable to verify account access" response) must not hide the
      // authenticated ASHA worker's owner-scoped local cache. Keep actual
      // authentication and authorization failures server-enforced.
      if ((error.statusCode == null || error.statusCode! >= 500) &&
          UserSession.currentRole != UserRole.doctor) {
        offline = true;
      } else {
        loadError = error.message;
      }
    } on Exception {
      loadError = 'Could not retrieve patient records. Please try again.';
    }
    // A Doctor's list must always come from the server-side assignment scope.
    // Local ASHA registrations are not proof of a Doctor assignment.
    if (loadError == null && UserSession.currentRole != UserRole.doctor) {
      try {
        final rows = await _repository.getRegistrations(
            ownerUserId: UserSession.currentUserId);
        localPatients = rows
            .map((row) =>
                Map<String, dynamic>.from(row)..['id'] = row['record_uuid'])
            .toList();
        final merged = <String, Map<String, dynamic>>{};
        for (final patient in patients) {
          final id = (patient['id'] ?? patient['record_uuid'])?.toString();
          if (id != null && id.isNotEmpty) merged[id] = patient;
        }
        final serverIds = merged.keys.toSet();
        for (final patient in localPatients) {
          final id = (patient['id'] ?? patient['record_uuid'])?.toString();
          if (id == null || id.isEmpty) continue;
          final existing = merged[id];
          // Keep server values authoritative while filling fields omitted by
          // list responses from the owner's durable local registration.
          merged[id] = existing == null
              ? patient
              : <String, dynamic>{...patient, ...existing};
        }
        patients = merged.values.toList();
        showingLocalRecords = offline
            ? localPatients.isNotEmpty
            : localPatients.any((patient) {
                final id = (patient['id'] ?? patient['record_uuid']).toString();
                return !serverIds.contains(id) ||
                    patient['sync_status'] != 'synced';
              });
      } on Exception {
        if (offline && patients.isEmpty) {
          loadError = 'Could not load patient records saved on this device.';
        }
      }
    }
    if (mounted) {
      setState(() {
        _patients = patients;
        _offline = offline;
        _showingLocalRecords = showingLocalRecords;
        _loadError = loadError;
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> get _filtered => _patients.where((patient) {
        final query = _query.trim().toLowerCase();
        if (query.isEmpty) return true;
        return (patient['name']?.toString().toLowerCase().contains(query) ??
                false) ||
            (patient['phone']?.toString().contains(query) ?? false);
      }).toList();

  String? _subtitleFor(Map<String, dynamic> patient) {
    final age = patient['age']?.toString().trim();
    final phone = patient['phone']?.toString().trim();
    final details = <String>[];

    if (age != null && age.isNotEmpty && age.toLowerCase() != 'null') {
      details.add('$age ${AppLanguage.instance.translate('years')}');
    }
    if (phone != null && phone.isNotEmpty && phone.toLowerCase() != 'null') {
      details.add(phone);
    }
    return details.isEmpty ? null : details.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    final results = _filtered;
    return Scaffold(
      appBar: AppBar(
          title: Text(AppLanguage.instance.translate('Patient Records'))),
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(AppMetrics.spaceL),
            child: TextField(
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                  hintText: AppLanguage.instance.translate("Search patient..."),
                  prefixIcon: const Icon(Icons.search_rounded,
                      color: AppColors.primary)),
            ),
          ),
          if (_offline || _showingLocalRecords)
            Padding(
              padding: const EdgeInsets.only(bottom: AppMetrics.spaceS),
              child: Text(AppLanguage.instance.translate(_offline
                  ? 'Server unavailable. Showing records saved on this device.'
                  : 'Some records are saved locally and may still be syncing.')),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _loadError != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(AppMetrics.spaceXL),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_loadError!, textAlign: TextAlign.center),
                              const SizedBox(height: AppMetrics.spaceM),
                              OutlinedButton.icon(
                                onPressed: _load,
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : results.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(AppMetrics.spaceXL),
                              child: Text(
                                  _query.isEmpty
                                      ? 'No patient records are available to this account yet.'
                                      : 'No patients match "$_query".',
                                  textAlign: TextAlign.center,
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(
                                  AppMetrics.spaceL,
                                  0,
                                  AppMetrics.spaceL,
                                  AppMetrics.spaceXL),
                              itemCount: results.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: AppMetrics.spaceS),
                              itemBuilder: (context, index) {
                                final patient = results[index];
                                final subtitle = _subtitleFor(patient);
                                final id =
                                    (patient['id'] ?? patient['record_uuid'])
                                        .toString();
                                return Card(
                                  child: ListTile(
                                    leading: const CircleAvatar(
                                        backgroundColor: AppColors.lightPink,
                                        child: Icon(Icons.person_outline,
                                            color: AppColors.primary)),
                                    title: Text(patient['name']?.toString() ??
                                        'Patient'),
                                    subtitle: subtitle == null
                                        ? null
                                        : Text(subtitle),
                                    trailing:
                                        const Icon(Icons.chevron_right_rounded),
                                    onTap: () => Navigator.of(context)
                                        .push(MaterialPageRoute(
                                            builder: (_) =>
                                                PatientDetailsScreen(
                                                    patientId: id,
                                                    initialPatient: patient,
                                                    repository: _repository)))
                                        .then((_) => _load()),
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ]),
      ),
      bottomNavigationBar: AppBottomNavigation(
          currentIndex: 1, onTap: (index) => handleTabTap(context, index, 1)),
    );
  }
}
