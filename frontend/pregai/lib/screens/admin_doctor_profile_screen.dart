import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/auth_api.dart';

class AdminDoctorProfileScreen extends StatefulWidget {
  const AdminDoctorProfileScreen({super.key, required this.doctorId});

  final String doctorId;

  @override
  State<AdminDoctorProfileScreen> createState() =>
      _AdminDoctorProfileScreenState();
}

class _AdminDoctorProfileScreenState extends State<AdminDoctorProfileScreen> {
  Map<String, dynamic>? _doctor;
  bool _loading = true;
  bool _acting = false;
  String? _error;

  static const _importantFields = <String, String>{
    'phone': 'Phone',
    'qualification': 'Medical qualification',
    'specialization': 'Specialization',
    'years_experience': 'Experience',
    'hospital_or_clinic': 'Clinic or hospital name',
    'clinic_type': 'Clinic or hospital type',
    'address': 'Street address',
    'state': 'State',
    'district': 'District',
    'city': 'City',
    'pin_code': 'PIN code',
    'consultation_timings': 'Consultation timings',
    'working_days': 'Working days',
    'languages_spoken': 'Languages spoken',
    'services_offered': 'Professional services',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final doctor = await AuthApi.getAdminDoctor(widget.doctorId);
      if (mounted) setState(() => _doctor = doctor);
    } on AuthApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _statusLabel(Object? value) => switch (value?.toString()) {
        'legacy' => 'Existing Doctor – Review Pending',
        'approved' => 'Profile Approved',
        'pending' => 'Pending Review',
        'additional_documents' => 'Additional Information Requested',
        'rejected' => 'Rejected',
        'suspended' => 'Suspended',
        _ => value?.toString() ?? 'Pending Review',
      };

  String _display(Object? value) {
    if (value == null) return '';
    if (value is List) {
      return value
          .map((item) => item.toString())
          .where((item) => item.isNotEmpty)
          .join(', ');
    }
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.startsWith('[')) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is List) return _display(decoded);
        } on FormatException {
          // Keep displaying the stored value if it is not valid JSON.
        }
      }
      return trimmed;
    }
    return value.toString();
  }

  List<String> _missing(Map<String, dynamic> doctor) => [
        for (final entry in _importantFields.entries)
          if (_display(doctor[entry.key]).isEmpty) entry.value,
      ];

  Future<void> _review(String action) async {
    final doctor = _doctor;
    if (doctor == null || _acting) return;
    var reasonText = '';
    final requiresReason = action != 'approve';
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(switch (action) {
          'approve' => 'Approve Profile',
          'reject' => 'Reject Profile',
          'additional_documents' => 'Request Additional Information',
          _ => 'Suspend Profile',
        }),
        content: TextField(
          maxLines: 3,
          onChanged: (value) => reasonText = value,
          decoration: InputDecoration(
            labelText:
                requiresReason ? 'Reason (required)' : 'Review note (optional)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (requiresReason && reasonText.trim().isEmpty) {
                return;
              }
              Navigator.pop(dialogContext, reasonText.trim());
            },
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (reason == null || !mounted) return;

    setState(() => _acting = true);
    try {
      await AuthApi.reviewProfessionalDoctor(
        doctor['id'].toString(),
        action,
        reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Doctor profile review saved.')),
      );
      Navigator.pop(context, true);
    } on AuthApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Widget _field(String label, Object? rawValue) {
    final value = _display(rawValue);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 175,
          child:
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        Expanded(child: SelectableText(value.isEmpty ? 'Not provided' : value)),
      ]),
    );
  }

  Widget _section(String title, List<Widget> children) => Card(
        margin: const EdgeInsets.only(top: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final doctor = _doctor;
    return Scaffold(
      appBar: AppBar(title: const Text('Doctor professional profile')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!),
                    TextButton(onPressed: _load, child: const Text('Retry')),
                  ]),
                )
              : doctor == null
                  ? const Center(child: Text('Doctor profile not found.'))
                  : _profile(doctor),
    );
  }

  Widget _profile(Map<String, dynamic> doctor) {
    final missing = _missing(doctor);
    final photoUrl = _display(doctor['photo_url']);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              CircleAvatar(
                radius: 34,
                backgroundImage:
                    photoUrl.isEmpty ? null : NetworkImage(photoUrl),
                onBackgroundImageError: photoUrl.isEmpty ? null : (_, __) {},
                child: photoUrl.isEmpty
                    ? const Icon(Icons.person, size: 36)
                    : null,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(doctor['full_name']?.toString() ?? 'Doctor',
                          style: Theme.of(context).textTheme.titleLarge),
                      Text(_display(doctor['email'])),
                      Text(_display(doctor['phone']).isEmpty
                          ? 'Phone not provided'
                          : _display(doctor['phone'])),
                      const SizedBox(height: 6),
                      Chip(
                          label: Text(_statusLabel(doctor['approval_status']))),
                    ]),
              ),
            ]),
          ),
        ),
        if (missing.isNotEmpty)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Important professional information is missing',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        )),
                    const SizedBox(height: 6),
                    Text(missing.join(' · ')),
                  ]),
            ),
          ),
        _section('Professional information', [
          _field('Medical qualification', doctor['qualification']),
          _field('Specialization', doctor['specialization']),
          _field('Medical registration number',
              doctor['medical_registration_number']),
          _field('State Medical Council', doctor['state_medical_council']),
          _field('Registration year', doctor['registration_year']),
          _field(
              'Experience',
              doctor['years_experience'] == null
                  ? null
                  : '${doctor['years_experience']} years'),
          _field(
              'Additional qualifications', doctor['additional_qualifications']),
        ]),
        _section('Clinic and location', [
          _field('Clinic / hospital', doctor['hospital_or_clinic']),
          _field('Clinic type', doctor['clinic_type']),
          _field('Full address', doctor['address']),
          _field('State', doctor['state']),
          _field('District', doctor['district']),
          _field('City', doctor['city']),
          _field('Locality', doctor['locality']),
          _field('PIN code', doctor['pin_code']),
        ]),
        _section('Practice details', [
          _field('Consultation timings', doctor['consultation_timings']),
          _field('Working days', doctor['working_days']),
          _field('Languages spoken', doctor['languages_spoken']),
          _field('Professional services', doctor['services_offered']),
        ]),
        _section('Review', [
          _field('Profile completion', '${doctor['profile_completion'] ?? 0}%'),
          _field('Current approval status',
              _statusLabel(doctor['approval_status'])),
          const SizedBox(height: 8),
          const Text(
            'Profile Approved means an Admin reviewed the submitted profile information. It does not mean official medical credentials were verified.',
          ),
        ]),
        if (doctor['verification_history'] is List &&
            (doctor['verification_history'] as List).isNotEmpty)
          _section('Profile review history', [
            for (final event in doctor['verification_history'] as List)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_statusLabel(event['action'])),
                subtitle: Text([
                  _display(event['reason']),
                  _display(event['created_at']),
                ].where((part) => part.isNotEmpty).join(' · ')),
              ),
          ]),
        const SizedBox(height: 16),
        Text('Admin actions', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _acting ? null : () => _review('approve'),
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Approve Profile'),
          ),
          OutlinedButton.icon(
            onPressed: _acting ? null : () => _review('reject'),
            icon: const Icon(Icons.cancel_outlined),
            label: const Text('Reject Profile'),
          ),
          OutlinedButton.icon(
            onPressed: _acting ? null : () => _review('additional_documents'),
            icon: const Icon(Icons.info_outline),
            label: const Text('Request Additional Information'),
          ),
          OutlinedButton.icon(
            onPressed: _acting ? null : () => _review('suspend'),
            icon: const Icon(Icons.pause_circle_outline),
            label: const Text('Suspend Profile'),
          ),
        ]),
        if (_acting) const LinearProgressIndicator(),
      ],
    );
  }
}
