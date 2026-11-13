import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../services/auth_api.dart';
import '../theme/app_theme.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  bool _loading = true;
  String? _error;
  int _patients = 0, _visits = 0, _low = 0, _moderate = 0, _high = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final patients = await AuthApi.getPatients();
      var visits = 0, low = 0, moderate = 0, high = 0;
      for (final summary in patients) {
        final id = summary['id']?.toString();
        if (id == null) continue;
        final patient = await AuthApi.getPatient(id);
        visits += (patient['anc_visits'] as List? ?? const []).length;
        for (final row in (patient['risk_assessments'] as List? ?? const [])) {
          if (row is! Map) continue;
          switch (row['risk_level']?.toString().toLowerCase()) {
            case 'low':
              low++;
            case 'moderate':
              moderate++;
            case 'high':
              high++;
          }
        }
      }
      if (mounted) {
        setState(() {
          _patients = patients.length;
          _visits = visits;
          _low = low;
          _moderate = moderate;
          _high = high;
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

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(AppLanguage.instance.translate('Reports & Summary'))),
      body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(_error!, textAlign: TextAlign.center)))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                          padding: const EdgeInsets.all(AppMetrics.spaceL),
                          children: [
                            Text(
                                AppLanguage.instance.translate(
                                    'Summary for records you are authorized to view'),
                                style: Theme.of(context).textTheme.bodyMedium),
                            const SizedBox(height: AppMetrics.spaceL),
                            _card(context, 'Patients', _patients,
                                Icons.people_alt_rounded, AppColors.primary),
                            _card(
                                context,
                                'ANC visits',
                                _visits,
                                Icons.medical_services_rounded,
                                AppColors.secondary),
                            _card(context, 'Low risk assessments', _low,
                                Icons.check_circle_rounded, AppColors.success),
                            _card(
                                context,
                                'Moderate risk assessments',
                                _moderate,
                                Icons.warning_rounded,
                                AppColors.warning),
                            _card(context, 'High risk assessments', _high,
                                Icons.dangerous_rounded, AppColors.danger),
                          ]))),
    );
  }

  Widget _card(BuildContext context, String label, int value, IconData icon,
          Color color) =>
      Card(
        child: ListTile(
            leading: Icon(icon, color: color),
            title: Text('$value',
                style: Theme.of(context).textTheme.headlineMedium),
            subtitle: Text(label)),
      );
}
