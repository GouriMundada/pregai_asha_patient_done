import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/auth_api.dart';

class DoctorProfileScreen extends StatefulWidget {
  const DoctorProfileScreen({super.key});

  @override
  State<DoctorProfileScreen> createState() => _DoctorProfileScreenState();
}

class _DoctorProfileScreenState extends State<DoctorProfileScreen> {
  final _fields = <String, TextEditingController>{};
  final _keys = const <String, String>{
    'phone': 'Phone number',
    'qualification': 'Medical qualification',
    'specialization': 'Specialization',
    'medical_registration_number': 'Medical registration / license number',
    'state_medical_council': 'State Medical Council',
    'registration_year': 'Registration year',
    'years_experience': 'Years of experience',
    'additional_qualifications': 'Additional qualifications',
    'hospital_or_clinic': 'Clinic / hospital name',
    'clinic_type': 'Clinic / hospital type',
    'address': 'Complete address',
    'state': 'State',
    'district': 'District',
    'city': 'City',
    'locality': 'Locality',
    'pin_code': 'PIN code',
    'consultation_timings': 'Consultation timings',
    'working_days': 'Working days (comma separated)',
    'consultation_fees': 'Consultation fees (optional)',
    'languages_spoken': 'Languages spoken (comma separated)',
    'services_offered': 'Professional services (comma separated)',
  };
  bool _loading = true;
  bool _saving = false;
  String _fullName = '';
  String? _photoUrl;
  Map<String, dynamic> _profile = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final key in _keys.keys) {
      _fields[key] = TextEditingController();
    }
    _load();
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  String _asText(dynamic value) {
    if (value is List) return value.join(', ');
    return value?.toString() ?? '';
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final profile = await AuthApi.getMyDoctorProfile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _fullName = profile['full_name']?.toString() ?? '';
        _photoUrl = profile['photo_url']?.toString();
        for (final key in _keys.keys) {
          _fields[key]!.text = _asText(profile[key]);
        }
        _loading = false;
      });
    } on AuthApiException catch (error) {
      if (mounted) setState(() { _error = error.message; _loading = false; });
    }
  }

  Future<void> _save() async {
    setState(() { _saving = true; _error = null; });
    final values = <String, dynamic>{'full_name': _fullName.trim()};
    for (final key in _keys.keys) {
      final value = _fields[key]!.text.trim();
      if (key == 'working_days' || key == 'languages_spoken' || key == 'services_offered') {
        values[key] = value.split(',').map((v) => v.trim()).where((v) => v.isNotEmpty).toList();
      } else if (key == 'registration_year' || key == 'years_experience') {
        values[key] = value.isEmpty ? null : int.tryParse(value);
      } else if (key == 'consultation_fees') {
        values[key] = value.isEmpty ? null : double.tryParse(value);
      } else {
        values[key] = value;
      }
    }
    try {
      _profile = await AuthApi.updateMyDoctorProfile(values);
      await _load();
    } on AuthApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickPhoto() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null) {
      setState(() => _error = 'Could not read the selected photograph.');
      return;
    }
    final contentType = file.extension?.toLowerCase() == 'png'
        ? 'image/png'
        : 'image/jpeg';
    setState(() { _saving = true; _error = null; });
    try {
      await AuthApi.uploadDoctorPhoto(
          bytes: bytes, fileName: file.name, contentType: contentType);
      await _load();
    } on AuthApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Doctor professional profile')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Row(children: [
                      CircleAvatar(radius: 38, backgroundImage: _photoUrl == null ? null : NetworkImage(_photoUrl!), child: _photoUrl == null ? const Icon(Icons.person, size: 36) : null),
                      const SizedBox(width: 12),
                      Expanded(child: Text('Profile completion: ${_profile['profile_completion'] ?? 0}%\nProfile status: ${_profile['approval_status'] == 'approved' ? 'Profile Approved' : _profile['approval_status'] ?? 'pending'}', style: Theme.of(context).textTheme.titleMedium)),
                    ]),
                    TextButton.icon(onPressed: _saving ? null : _pickPhoto, icon: const Icon(Icons.photo_camera_outlined), label: const Text('Upload profile photograph (optional)')),
                    const SizedBox(height: 8),
                    TextFormField(initialValue: _fullName, decoration: const InputDecoration(labelText: 'Full name'), onChanged: (value) => _fullName = value),
                    for (final entry in _keys.entries)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: TextField(
                          controller: _fields[entry.key],
                          keyboardType: {'registration_year', 'years_experience', 'consultation_fees', 'pin_code'}.contains(entry.key) ? TextInputType.number : TextInputType.text,
                          maxLines: {'address', 'additional_qualifications', 'services_offered'}.contains(entry.key) ? 3 : 1,
                          decoration: InputDecoration(labelText: entry.value),
                        ),
                      ),
                    const SizedBox(height: 14),
                    if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                    const SizedBox(height: 16),
                    FilledButton.icon(onPressed: _saving ? null : _save, icon: _saving ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_outlined), label: const Text('Save profile')),
                    if (_profile['verification_history'] is List) ...[
                      const SizedBox(height: 24),
                      Text('Profile review history', style: Theme.of(context).textTheme.titleLarge),
                      for (final event in _profile['verification_history'] as List)
                        ListTile(title: Text(event['action']?.toString() ?? ''), subtitle: Text('${event['reason'] ?? ''} · ${event['created_at'] ?? ''}')),
                    ],
                  ],
                ),
              ),
      );
}
