import 'package:flutter/material.dart';

import '../services/auth_api.dart';
import '../session/user_session.dart';
import 'admin_doctor_registration_screen.dart';
import 'admin_doctor_profile_screen.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  String? _filter;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _doctors = [];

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
      final doctors = await AuthApi.getAdminDoctors(status: _filter);
      if (mounted) setState(() => _doctors = doctors);
    } on AuthApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _registerDoctor() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AdminDoctorRegistrationScreen()),
    );
    if (created == true && mounted) await _load();
  }

  Future<void> _editDoctor(Map<String, dynamic> doctor) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
          builder: (_) => AdminDoctorRegistrationScreen(doctor: doctor)),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _viewDoctor(Map<String, dynamic> doctor) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            AdminDoctorProfileScreen(doctorId: doctor['id'].toString()),
      ),
    );
    if (changed == true && mounted) await _load();
  }

  Future<void> _verificationAction(String id, String action) async {
    var reasonText = '';
    final requiresReason = action != 'approve';
    final label = switch (action) {
      'approve' => 'Approve Profile',
      'reject' => 'Reject Profile',
      'additional_documents' => 'Request Additional Information',
      _ => 'Suspend Profile',
    };
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(label),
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
              if (requiresReason && reasonText.trim().isEmpty) return;
              Navigator.pop(dialogContext, reasonText.trim());
            },
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (reason != null) {
      await _mutate(() => AuthApi.reviewProfessionalDoctor(id, action, reason));
    }
  }

  Future<void> _mutate(Future<Map<String, dynamic>> Function() action) async {
    try {
      await action();
      await _load();
    } on AuthApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Admin dashboard'),
          actions: [
            IconButton(
              tooltip: 'Sign out',
              onPressed: () {
                UserSession.logout();
                Navigator.of(context)
                    .pushNamedAndRemoveUntil('/login', (_) => false);
              },
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _registerDoctor,
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Register Doctor'),
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
            children: [
              Text('Doctor management',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _filter,
                decoration: const InputDecoration(labelText: 'Approval status'),
                items: const [
                  DropdownMenuItem<String?>(
                      value: null, child: Text('All Doctors')),
                  DropdownMenuItem<String?>(
                      value: 'pending', child: Text('Pending')),
                  DropdownMenuItem<String?>(
                      value: 'approved', child: Text('Approved')),
                  DropdownMenuItem<String?>(
                      value: 'rejected', child: Text('Rejected')),
                  DropdownMenuItem<String?>(
                      value: 'legacy',
                      child: Text('Existing Doctor – Review Pending')),
                  DropdownMenuItem<String?>(
                      value: 'additional_documents',
                      child: Text('Additional documents requested')),
                  DropdownMenuItem<String?>(
                      value: 'suspended', child: Text('Suspended')),
                ],
                onChanged: (value) {
                  setState(() => _filter = value);
                  _load();
                },
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error == null && _doctors.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('No Doctor accounts found.')),
                )
              else
                for (final doctor in _doctors) _doctorCard(doctor),
            ],
          ),
        ),
      );

  Widget _doctorCard(Map<String, dynamic> doctor) {
    final id = doctor['id'].toString();
    final approval = doctor['approval_status']?.toString() ?? 'legacy';
    final active = doctor['is_active'] == true;
    final details = [
      doctor['email'],
      doctor['phone'],
      doctor['hospital_or_clinic'],
      doctor['specialization'],
      doctor['qualification'],
      doctor['medical_registration_number'],
      doctor['state_medical_council'],
      doctor['registration_year'],
      doctor['years_experience'] == null
          ? null
          : '${doctor['years_experience']} years experience',
      doctor['additional_qualifications'],
      doctor['clinic_type'],
      doctor['location'],
      doctor['address'],
      doctor['locality'],
      doctor['city'],
      doctor['district'],
      doctor['state'],
      doctor['pin_code'],
      doctor['consultation_timings'],
      doctor['working_days'],
      doctor['languages_spoken'],
      doctor['services_offered'],
    ]
        .where((value) => value != null && value.toString().isNotEmpty)
        .join(' • ');
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 7),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(doctor['full_name']?.toString() ?? 'Doctor',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 5),
          Text(details),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            Chip(
                label: Text(switch (approval) {
              'legacy' => 'Existing Doctor – Review Pending',
              'approved' => 'Profile Approved',
              'pending' => 'Pending Review',
              'additional_documents' => 'Additional Information Requested',
              'rejected' => 'Rejected',
              'suspended' => 'Suspended',
              _ => approval,
            })),
            Chip(label: Text(active ? 'Active' : 'Inactive')),
            Chip(label: Text('Profile ${doctor['profile_completion'] ?? 0}%')),
          ]),
          if (approval != 'approved' && approval != 'suspended')
            Wrap(spacing: 8, children: [
              TextButton.icon(
                onPressed: () => _verificationAction(id, 'approve'),
                icon: const Icon(Icons.check),
                label: const Text('Approve Profile'),
              ),
              TextButton.icon(
                  onPressed: () => _verificationAction(id, 'reject'),
                  icon: const Icon(Icons.close),
                  label: const Text('Reject Profile')),
              TextButton.icon(
                  onPressed: () =>
                      _verificationAction(id, 'additional_documents'),
                  icon: const Icon(Icons.info_outline),
                  label: const Text('Request Additional Information')),
            ]),
          if (approval == 'approved')
            TextButton.icon(
                onPressed: () => _verificationAction(id, 'suspend'),
                icon: const Icon(Icons.pause_circle_outline),
                label: const Text('Suspend Profile')),
          if (doctor['verification_history'] is List &&
              (doctor['verification_history'] as List).isNotEmpty)
            ExpansionTile(
                title: const Text('Profile review history'),
                children: [
                  for (final event in doctor['verification_history'] as List)
                    ListTile(
                        title: Text(event['action']?.toString() ?? ''),
                        subtitle: Text(
                            '${event['reason'] ?? ''} · ${event['created_at'] ?? ''}'))
                ]),
          TextButton.icon(
            onPressed: () => _viewDoctor(doctor),
            icon: const Icon(Icons.assignment_ind_outlined),
            label: const Text('View Full Profile'),
          ),
          TextButton.icon(
            onPressed: () => _editDoctor(doctor),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit details'),
          ),
          if (approval == 'approved' || approval == 'legacy')
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Account active'),
              value: active,
              onChanged: (value) =>
                  _mutate(() => AuthApi.setAdminDoctorActive(id, value)),
            ),
        ]),
      ),
    );
  }
}
