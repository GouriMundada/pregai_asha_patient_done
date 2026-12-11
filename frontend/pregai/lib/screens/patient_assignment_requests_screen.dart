import 'package:flutter/material.dart';

import '../localization/app_language.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';

class PatientAssignmentRequestsScreen extends StatefulWidget {
  const PatientAssignmentRequestsScreen({super.key});

  @override
  State<PatientAssignmentRequestsScreen> createState() =>
      _PatientAssignmentRequestsScreenState();
}

class _PatientAssignmentRequestsScreenState
    extends State<PatientAssignmentRequestsScreen> {
  bool _loading = true;
  String? _error;
  String? _workingOn;
  List<Map<String, dynamic>> _requests = [];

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
      final requests = await AuthApi.getPendingPatientAssignmentRequests();
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _loading = false;
      });
    } on AuthApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } on Exception {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load patient assignment requests.';
        _loading = false;
      });
    }
  }

  Future<void> _respond(Map<String, dynamic> request,
      {required bool accept}) async {
    final id = request['id']?.toString();
    if (id == null || id.isEmpty) return;
    setState(() => _workingOn = id);
    try {
      await AuthApi.respondToPatientAssignmentRequest(id, accept: accept);
      if (!mounted) return;
      setState(() {
        _requests.removeWhere((item) => item['id']?.toString() == id);
        _workingOn = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(accept
            ? 'Patient assignment accepted.'
            : 'Patient assignment rejected.'),
      ));
    } on AuthApiException catch (error) {
      if (!mounted) return;
      setState(() => _workingOn = null);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
      await _load();
    } on Exception {
      if (!mounted) return;
      setState(() => _workingOn = null);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Could not update the assignment request.'),
      ));
    }
  }

  String _requestDate(Object? value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return 'Date unavailable';
    final date = parsed.toLocal();
    return '${date.day.toString().padLeft(2, '0')}/'
        '${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
        title:
            Text(AppLanguage.instance.translate('Patient Assignment Requests')),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(AppMetrics.spaceL),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: AppMetrics.spaceM),
                          OutlinedButton.icon(
                            onPressed: _load,
                            icon: const Icon(Icons.refresh),
                            label:
                                Text(AppLanguage.instance.translate('Retry')),
                          ),
                        ],
                      ),
                    ),
                  )
                : _requests.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(AppMetrics.spaceL),
                          child: Text(
                            AppLanguage.instance.translate(
                                'No pending patient assignment requests.'),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          padding: const EdgeInsets.all(AppMetrics.spaceL),
                          itemCount: _requests.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: AppMetrics.spaceS),
                          itemBuilder: (context, index) {
                            final request = _requests[index];
                            final id = request['id']?.toString() ?? '';
                            final busy = _workingOn == id;
                            return Card(
                              child: Padding(
                                padding:
                                    const EdgeInsets.all(AppMetrics.spaceM),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      request['patient_name']?.toString() ??
                                          'Patient',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${AppLanguage.instance.translate('Requested')}: ${_requestDate(request['requested_at'])}',
                                    ),
                                    const SizedBox(height: AppMetrics.spaceM),
                                    Wrap(
                                      spacing: AppMetrics.spaceS,
                                      runSpacing: AppMetrics.spaceS,
                                      children: [
                                        OutlinedButton(
                                          onPressed: busy
                                              ? null
                                              : () => _respond(request,
                                                  accept: false),
                                          child: Text(AppLanguage.instance
                                              .translate('Reject')),
                                        ),
                                        FilledButton(
                                          onPressed: busy
                                              ? null
                                              : () => _respond(request,
                                                  accept: true),
                                          child: Text(AppLanguage.instance
                                              .translate('Accept')),
                                        ),
                                      ],
                                    ),
                                    if (busy)
                                      const Padding(
                                        padding: EdgeInsets.only(top: 8),
                                        child: LinearProgressIndicator(),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
      ),
    );
  }
}
