import 'package:flutter/material.dart';

import '../models/doctor_directory_entry.dart';
import '../services/auth_api.dart';

class DoctorProfileViewScreen extends StatefulWidget {
  final DoctorDirectoryEntry doctor;
  const DoctorProfileViewScreen({super.key, required this.doctor});

  @override
  State<DoctorProfileViewScreen> createState() => _DoctorProfileViewScreenState();
}

class _DoctorProfileViewScreenState extends State<DoctorProfileViewScreen> {
  Map<String, dynamic>? _profile;
  String? _error;

  @override
  void initState() {
    super.initState();
    AuthApi.doctorProfile(widget.doctor.id).then((value) {
      if (mounted) setState(() => _profile = value);
    }).onError<AuthApiException>((error, _) {
      if (mounted) setState(() => _error = error.message);
    });
  }

  String _text(String key, {String fallback = '—'}) {
    final value = _profile?[key];
    if (value == null || value.toString().trim().isEmpty) return fallback;
    if (value is List) return value.join(', ');
    return value.toString();
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 140, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: Text(value)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final doctor = widget.doctor;
    return Scaffold(
      appBar: AppBar(title: const Text('Doctor profile')),
      body: _error != null
          ? Center(child: Text(_error!))
          : _profile == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.all(20), children: [
                  Center(child: CircleAvatar(radius: 48, backgroundImage: _profile!['photo_url'] == null ? null : NetworkImage(_profile!['photo_url'].toString()), child: _profile!['photo_url'] == null ? const Icon(Icons.person, size: 48) : null)),
                  const SizedBox(height: 12),
                  Center(child: Text(_text('full_name'), style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center)),
                  Center(child: Wrap(spacing: 8, children: [
                    if (doctor.profileApproved) const Chip(avatar: Icon(Icons.check_circle_outline, color: Colors.green), label: Text('Profile Approved')),
                    if (doctor.specialization?.isNotEmpty == true) Chip(label: Text(doctor.specialization!)),
                  ])),
                  const SizedBox(height: 12),
                  _row('Qualification', _text('qualification')),
                  _row('Specialization', _text('specialization')),
                  _row('Experience', _text('years_experience') == '—' ? '—' : '${_text('years_experience')} years'),
                  _row('Additional qualifications', _text('additional_qualifications')),
                  _row('Clinic / hospital', _text('hospital_or_clinic')),
                  _row('Facility type', _text('clinic_type')),
                  _row('Address', _text('address')),
                  _row('Locality', _text('locality')),
                  _row('City / District', '${_text('city')}, ${_text('district')}'),
                  _row('State / PIN', '${_text('state')} · ${_text('pin_code')}'),
                  _row('Consultation timings', _text('consultation_timings')),
                  _row('Working days', _text('working_days')),
                  _row('Languages', _text('languages_spoken')),
                  _row('Services', _text('services_offered')),
                  if (_profile!['consultation_fees'] != null) _row('Consultation fees', '₹${_text('consultation_fees')}'),
                  const SizedBox(height: 18),
                  FilledButton.icon(onPressed: () => Navigator.of(context).pop(doctor), icon: const Icon(Icons.person_add_alt_1), label: const Text('Select This Doctor')),
                ]),
    );
  }
}
