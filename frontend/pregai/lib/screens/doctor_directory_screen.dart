import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

import '../data/patient_repository.dart';
import '../models/doctor_directory_entry.dart';
import '../services/auth_api.dart';
import 'doctor_profile_view_screen.dart';

class DoctorDirectoryScreen extends StatefulWidget {
  final PatientRepository? repository;
  final Stream<List<ConnectivityResult>>? connectivityChanges;

  const DoctorDirectoryScreen(
      {super.key, this.repository, this.connectivityChanges});

  @override
  State<DoctorDirectoryScreen> createState() => _DoctorDirectoryScreenState();
}

class _DoctorDirectoryScreenState extends State<DoctorDirectoryScreen> {
  static const _cacheMaxAge = Duration(hours: 24);
  static const _filters = <String, String>{
    'name': 'Doctor name',
    'specialization': 'Specialization',
    'hospital': 'Hospital / clinic',
    'city': 'City',
    'district': 'District',
    'state': 'State',
    'pin_code': 'PIN code',
  };
  final _controllers = <String, TextEditingController>{};
  List<DoctorDirectoryEntry> _doctors = const [];
  bool _loading = true;
  String? _error;
  bool _offline = false;
  bool _cacheExpired = false;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  PatientRepository get _repository => widget.repository ?? PatientRepository();

  @override
  void initState() {
    super.initState();
    for (final key in _filters.keys) {
      _controllers[key] = TextEditingController();
    }
    _connectivitySubscription =
        (widget.connectivityChanges ?? Connectivity().onConnectivityChanged)
            .listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final filters = {
        for (final entry in _controllers.entries) entry.key: entry.value.text,
      };
      final result = await AuthApi.getDoctorDirectory(filters: filters);
      if (filters.values.every((value) => value.trim().isEmpty)) {
        try {
          await _repository.saveDoctorDirectoryCache(
              result.map((doctor) => doctor.toJson()).toList());
        } catch (error) {
          debugPrint('[doctor-directory] local cache save failed: $error');
        }
      }
      if (mounted) {
        setState(() {
          _doctors = result;
          _offline = false;
          _cacheExpired = false;
          _loading = false;
        });
      }
    } on AuthApiException catch (error) {
      if (error.statusCode == 401 || error.statusCode == 403) {
        if (mounted) {
          setState(() {
            _doctors = const [];
            _error = error.message;
            _loading = false;
          });
        }
      } else {
        await _loadCached();
      }
    } on Exception {
      await _loadCached();
    }
  }

  Future<void> _loadCached() async {
    try {
      final rows = await _repository.getDoctorDirectoryCache();
      final now = DateTime.now().toUtc();
      final valid = <DoctorDirectoryEntry>[];
      var hasExpiredCache = false;
      for (final row in rows) {
        final cachedAt = DateTime.tryParse(row['cached_at']?.toString() ?? '');
        if (cachedAt == null ||
            now.difference(cachedAt.toUtc()) > _cacheMaxAge) {
          hasExpiredCache = true;
          continue;
        }
        final decoded = jsonDecode(row['snapshot_json'].toString());
        if (decoded is! Map) continue;
        final doctor =
            DoctorDirectoryEntry.fromJson(Map<String, dynamic>.from(decoded));
        if (doctor.id.isNotEmpty &&
            doctor.fullName.isNotEmpty &&
            doctor.profileApproved) {
          valid.add(doctor);
        }
      }
      final filtered = valid.where(_matchesCurrentFilters).toList();
      if (mounted) {
        setState(() {
          _doctors = filtered;
          _offline = true;
          _cacheExpired = hasExpiredCache && filtered.isEmpty;
          _error = filtered.isEmpty && !hasExpiredCache
              ? 'No cached Doctor directory is available. Connect to the internet to load approved Doctors.'
              : null;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _doctors = const [];
          _offline = true;
          _error =
              'No cached Doctor directory is available. Connect to the internet to load approved Doctors.';
          _loading = false;
        });
      }
    }
  }

  bool _matchesCurrentFilters(DoctorDirectoryEntry doctor) {
    final values = <String, String>{
      'name': doctor.fullName,
      'specialization': doctor.specialization ?? '',
      'hospital': doctor.hospitalOrClinic ?? '',
      'city': doctor.city ?? '',
      'district': doctor.district ?? '',
      'state': doctor.state ?? '',
      'pin_code': doctor.pinCode ?? '',
    };
    return values.entries.every((entry) {
      final query = _controllers[entry.key]!.text.trim();
      return query.isEmpty ||
          entry.value.toLowerCase().contains(query.toLowerCase());
    });
  }

  void _select(DoctorDirectoryEntry doctor) =>
      Navigator.of(context).pop(doctor);

  Future<void> _view(DoctorDirectoryEntry doctor) async {
    final selected = await Navigator.of(context).push<DoctorDirectoryEntry>(
      MaterialPageRoute(
          builder: (_) => DoctorProfileViewScreen(doctor: doctor)),
    );
    if (selected != null && mounted) Navigator.of(context).pop(selected);
  }

  Widget _doctorCard(DoctorDirectoryEntry doctor) => Card(
        margin: const EdgeInsets.symmetric(vertical: 7),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(
                  radius: 28,
                  backgroundImage: doctor.photoUrl == null
                      ? null
                      : NetworkImage(doctor.photoUrl!),
                  child: doctor.photoUrl == null
                      ? const Icon(Icons.person)
                      : null),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Row(children: [
                      Expanded(
                          child: Text(doctor.fullName,
                              style: Theme.of(context).textTheme.titleMedium)),
                      if (doctor.profileApproved)
                        const Icon(Icons.check_circle_outline,
                            color: Colors.green, size: 20)
                    ]),
                    if (doctor.specialization != null)
                      Text(doctor.specialization!),
                    if (doctor.qualification != null)
                      Text(doctor.qualification!),
                    if (doctor.yearsExperience != null)
                      Text('${doctor.yearsExperience} years experience'),
                    if (doctor.hospitalOrClinic != null)
                      Text(
                          '${doctor.hospitalOrClinic}${doctor.clinicType == null ? '' : ' · ${doctor.clinicType}'}'),
                    if (doctor.city != null || doctor.state != null)
                      Text(
                          '${doctor.city ?? ''}${doctor.city != null && doctor.state != null ? ', ' : ''}${doctor.state ?? ''}'),
                    if (doctor.languages.isNotEmpty)
                      Text('Languages: ${doctor.languages.join(', ')}'),
                  ])),
            ]),
            Align(
                alignment: Alignment.centerRight,
                child: Wrap(spacing: 8, children: [
                  TextButton.icon(
                      onPressed: () => _view(doctor),
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('View Profile')),
                  if (_offline)
                    FilledButton.tonalIcon(
                      onPressed:
                          doctor.profileApproved ? () => _select(doctor) : null,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('Select Doctor'),
                    ),
                ])),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Doctor Directory')),
        body: Column(children: [
          ExpansionTile(
            initiallyExpanded: false,
            title: const Text('Search and filters'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              for (final entry in _filters.entries)
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextField(
                        controller: _controllers[entry.key],
                        decoration: InputDecoration(
                            labelText: entry.value, isDense: true),
                        onSubmitted: (_) => _load())),
              Row(children: [
                TextButton(
                    onPressed: () {
                      for (final c in _controllers.values) {
                        c.clear();
                      }
                      _load();
                    },
                    child: const Text('Clear')),
                const Spacer(),
                FilledButton.icon(
                    onPressed: _loading ? null : _load,
                    icon: const Icon(Icons.search),
                    label: const Text('Search'))
              ]),
            ],
          ),
          Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                          padding: const EdgeInsets.all(24),
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 8),
                            TextButton.icon(
                                onPressed: _load,
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retry')),
                          ]),
                        ))
                      : _doctors.isEmpty
                          ? Center(
                              child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _cacheExpired
                                    ? 'The cached Doctor directory has expired. Connect to refresh the approved Doctor list.'
                                    : _offline
                                        ? (_error ??
                                            'No cached Doctor directory is available.')
                                        : 'No approved Doctor profiles match these filters.',
                                textAlign: TextAlign.center,
                              ),
                            ))
                          : RefreshIndicator(
                              onRefresh: _load,
                              child: ListView(
                                  padding: const EdgeInsets.all(12),
                                  children: [
                                    for (final doctor in _doctors)
                                      _doctorCard(doctor)
                                  ]))),
        ]),
      );
}
