import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../theme/app_theme.dart';
import '../widgets/section_header.dart';
import 'nutrition_preferences_screen.dart';
import '../models/patient.dart';

class RiskResultScreen extends StatelessWidget {
  final Map<String, dynamic> result;
  final Map<String, dynamic> patient;

  const RiskResultScreen({
    super.key,
    required this.result,
    required this.patient,
  });

  String _display(dynamic value, {String fallback = 'Not recorded'}) {
    if (value == null || value.toString().trim().isEmpty) return fallback;
    return value.toString();
  }

  List<String> _stringList(dynamic value) {
    if (value is! List) return [];
    return value.map((item) => item.toString()).toList();
  }

  String _formatLabel(String value) {
    return value
        .replaceAll('_', ' ')
        .split(' ')
        .where((part) => part.isNotEmpty)
        .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
        .join(' ');
  }

  Widget _indicator(String label, dynamic value, {String unit = ''}) {
    final displayValue = _display(value);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.monitor_heart_outlined),
        title: Text(label),
        subtitle: Text(
          displayValue == 'Not recorded' || displayValue == 'Not recorded'
              ? displayValue
              : '$displayValue$unit',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    final level = _display(result['risk_level'], fallback: 'Unavailable');
    final normalizedLevel = level.toLowerCase();

    final color = switch (normalizedLevel) {
      'high' => AppColors.danger,
      'moderate' || 'medium' => AppColors.warning,
      'low' => AppColors.success,
      _ => AppColors.greyText,
    };

    final explanations = _stringList(result['explanation']);
    final recommendations = _stringList(result['recommendations']);
    final missing = _stringList(result['missing_information']);
    final triggeredRules = _stringList(result['triggered_rules']);

    final pregnancies = patient['pregnancies'];
    final ancVisits = patient['anc_visits'];

    final pregnancy = pregnancies is List && pregnancies.isNotEmpty
        ? Map<String, dynamic>.from(pregnancies.first as Map)
        : <String, dynamic>{};

    final ancVisit = ancVisits is List && ancVisits.isNotEmpty
        ? Map<String, dynamic>.from(ancVisits.first as Map)
        : <String, dynamic>{};

    final pregnancyData = pregnancy.isNotEmpty
        ? pregnancy
        : Map<String, dynamic>.from(
            patient['pregnancy'] is Map ? patient['pregnancy'] as Map : {},
          );

    return Scaffold(
      appBar: AppBar(
          title:
              Text(AppLanguage.instance.translate('Risk Assessment Result'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppMetrics.spaceL),
          children: [
            Card(
              color: color.withValues(alpha: 0.1),
              child: Padding(
                padding: const EdgeInsets.all(AppMetrics.spaceL),
                child: Column(
                  children: [
                    Icon(
                      Icons.health_and_safety_outlined,
                      color: color,
                      size: 48,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      level.toUpperCase(),
                      style: TextStyle(
                        color: color,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                        'for ${_display(patient['name'], fallback: 'Patient')}'),
                    if (result['assessment_status'] == 'incomplete')
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          AppLanguage.instance.translate(
                              'Assessment incomplete: some information is missing.'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (result['flag_for_doctor'] == true)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          AppLanguage.instance
                              .translate('Medical review is recommended.'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            SectionHeader(
              title: AppLanguage.instance.translate("Key Indicators"),
              icon: Icons.monitor_heart_outlined,
            ),
            _indicator('Age', patient['age'], unit: ' years'),
            _indicator(
              'Gestational Age',
              ancVisit['gestational_age_weeks'] ??
                  pregnancyData['gestational_age_weeks'],
              unit: ' weeks',
            ),
            _indicator('Systolic Blood Pressure', ancVisit['systolic_bp'],
                unit: ' mmHg'),
            _indicator('Diastolic Blood Pressure', ancVisit['diastolic_bp'],
                unit: ' mmHg'),
            _indicator('Hemoglobin', ancVisit['hemoglobin'], unit: ' g/dL'),
            _indicator('Maternal Heart Rate', ancVisit['maternal_heart_rate'],
                unit: ' bpm'),
            _indicator('Fetal Heart Rate', ancVisit['fetal_heart_rate'],
                unit: ' bpm'),
            _indicator('Weight', ancVisit['weight'], unit: ' kg'),
            _indicator('Temperature', ancVisit['temperature'], unit: ' °C'),
            _indicator('Blood Glucose', ancVisit['blood_glucose']),
            _indicator('Urine Protein', ancVisit['urine_protein']),
            _indicator(
              'Pregnancy Type',
              pregnancyData['pregnancy_type'],
            ),
            _indicator('Gravidity', pregnancyData['gravidity']),
            _indicator('Parity', pregnancyData['parity']),
            _indicator('Symptoms', ancVisit['symptoms']),
            _indicator(
              'Decreased Fetal Movement',
              ancVisit['decreased_fetal_movement'],
            ),
            _indicator(
              'Severe Headache or Blurred Vision',
              ancVisit['severe_headache_blurred_vision'],
            ),
            _indicator(
              'Epigastric or Right Upper Abdominal Pain',
              ancVisit['epigastric_ruq_pain'],
            ),
            _indicator('Vaginal Bleeding', ancVisit['vaginal_bleeding']),
            _indicator('Fluid Leakage', ancVisit['fluid_leakage']),
            SectionHeader(
              title: AppLanguage.instance.translate("AI Findings"),
              icon: Icons.psychology_outlined,
            ),
            if (result['risk_score'] != null)
              _indicator('Risk Score', result['risk_score']),
            if (triggeredRules.isEmpty)
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(AppLanguage.instance
                    .translate('No triggered rules were returned.')),
              )
            else
              ...triggeredRules.map(
                (rule) => ListTile(
                  dense: true,
                  leading: Icon(Icons.check_circle_outline, color: color),
                  title: Text(_formatLabel(rule)),
                ),
              ),
            SectionHeader(
              title:
                  AppLanguage.instance.translate("Why This Result Was Given"),
              icon: Icons.fact_check_outlined,
            ),
            if (explanations.isEmpty)
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(
                  AppLanguage.instance.translate(
                      'No additional explanation was returned by the assessment.'),
                ),
              )
            else
              ...explanations.map(
                (item) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.circle, size: 8),
                  title: Text(item),
                ),
              ),
            if (missing.isNotEmpty) ...[
              SectionHeader(
                title:
                    AppLanguage.instance.translate("Information Not Recorded"),
                icon: Icons.info_outline,
              ),
              ...missing.map(
                (item) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.help_outline),
                  title: Text(_formatLabel(item)),
                ),
              ),
            ],
            SectionHeader(
              title: AppLanguage.instance.translate("Recommended Actions"),
              icon: Icons.assignment_turned_in_outlined,
            ),
            if (recommendations.isEmpty)
              ListTile(
                leading: const Icon(Icons.medical_services_outlined),
                title: Text(
                  AppLanguage.instance.translate(
                      'Discuss the recorded information with a qualified healthcare professional.'),
                ),
              )
            else
              ...recommendations.map(
                (item) => ListTile(
                  dense: true,
                  leading: const Icon(Icons.arrow_right),
                  title: Text(item),
                ),
              ),
            const SizedBox(height: AppMetrics.spaceM),
            Text(
              _display(
                result['safety_note'],
                fallback:
                    'This rule-based decision support is not a diagnosis and does not replace a qualified healthcare professional. Seek urgent care for danger signs.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppMetrics.spaceM),
            FilledButton.icon(
              onPressed: () {
                final pregnancyType =
                    (pregnancyData['pregnancy_type'] ?? 'singleton')
                        .toString()
                        .toLowerCase();
                final protein = (ancVisit['urine_protein'] ?? 'Negative')
                    .toString()
                    .toLowerCase()
                    .replaceAll('+', '')
                    .trim();
                final glucoseType =
                    (ancVisit['blood_glucose_type'] ?? 'fasting')
                        .toString()
                        .toLowerCase();

                final dietPatient = Patient(
                  id: (patient['id'] ?? '').toString(),
                  name: (patient['name'] ?? 'Patient').toString(),
                  age: int.tryParse('${patient['age']}') ?? 0,
                  phone: (patient['phone'] ?? '').toString(),
                  address: (patient['address'] ?? '').toString(),
                  preferredLanguage:
                      (patient['preferred_language'] ?? 'English').toString(),
                  gravidity: int.tryParse('${pregnancyData['gravidity']}') ?? 1,
                  parity: int.tryParse('${pregnancyData['parity']}') ?? 0,
                  pregnancyType: pregnancyType.contains('twin') ||
                          pregnancyType.contains('multiple')
                      ? PregnancyType.twinsOrMore
                      : PregnancyType.singleton,
                  previousPreeclampsia:
                      pregnancyData['previous_preeclampsia'] == true ||
                          pregnancyData['previous_preeclampsia'] == 1,
                  previousGestationalDiabetes:
                      pregnancyData['previous_gestational_diabetes'] == true ||
                          pregnancyData['previous_gestational_diabetes'] == 1,
                  previousCSection:
                      pregnancyData['previous_c_section'] == true ||
                          pregnancyData['previous_c_section'] == 1,
                  lmp: (pregnancyData['lmp'] ?? '').toString(),
                  gestationalAge: int.tryParse(
                        '${ancVisit['gestational_age_weeks'] ?? pregnancyData['gestational_age_weeks']}',
                      ) ??
                      0,
                  edd: (pregnancyData['edd'] ?? '').toString(),
                  lastAncVisit: (ancVisit['visit_date'] ?? '').toString(),
                  systolicBP: int.tryParse('${ancVisit['systolic_bp']}') ?? 0,
                  diastolicBP: int.tryParse('${ancVisit['diastolic_bp']}') ?? 0,
                  maternalHeartRate:
                      int.tryParse('${ancVisit['maternal_heart_rate']}') ?? 78,
                  fetalHeartRate:
                      int.tryParse('${ancVisit['fetal_heart_rate']}') ?? 140,
                  weight: double.tryParse('${ancVisit['weight']}') ?? 0,
                  temperature:
                      double.tryParse('${ancVisit['temperature']}') ?? 37,
                  hemoglobin: double.tryParse('${ancVisit['hemoglobin']}') ?? 0,
                  urineProtein: switch (protein) {
                    'trace' => UrineProtein.trace,
                    '1' => UrineProtein.plus1,
                    '2' => UrineProtein.plus2,
                    '3' => UrineProtein.plus3,
                    '4' => UrineProtein.plus4,
                    _ => UrineProtein.negative,
                  },
                  bloodGlucose: double.tryParse('${ancVisit['blood_glucose']}')
                          ?.round() ??
                      0,
                  glucoseMeasurementType: switch (glucoseType) {
                    'random' => GlucoseMeasurementType.random,
                    'post_ogtt' ||
                    'two_hour_post_glucose' =>
                      GlucoseMeasurementType.twoHourPostGlucose,
                    _ => GlucoseMeasurementType.fasting,
                  },
                  riskLevel: switch (normalizedLevel) {
                    'high' => RiskLevel.high,
                    'moderate' || 'medium' => RiskLevel.medium,
                    _ => RiskLevel.low,
                  },
                  symptoms: ancVisit['symptoms'] is List
                      ? (ancVisit['symptoms'] as List)
                          .map((item) => item.toString())
                          .toList()
                      : const [],
                  decreasedFetalMovement:
                      ancVisit['decreased_fetal_movement'] == true ||
                          ancVisit['decreased_fetal_movement'] == 1,
                  severeHeadacheOrBlurredVision:
                      ancVisit['severe_headache_blurred_vision'] == true ||
                          ancVisit['severe_headache_blurred_vision'] == 1,
                  epigastricOrRuqPain:
                      ancVisit['epigastric_ruq_pain'] == true ||
                          ancVisit['epigastric_ruq_pain'] == 1,
                  vaginalBleeding: ancVisit['vaginal_bleeding'] == true ||
                      ancVisit['vaginal_bleeding'] == 1,
                  fluidLeakage: ancVisit['fluid_leakage'] == true ||
                      ancVisit['fluid_leakage'] == 1,
                );

                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        NutritionPreferencesScreen(patient: dietPatient),
                  ),
                );
              },
              icon: const Icon(Icons.restaurant_menu),
              label: Text(
                  AppLanguage.instance.translate('Personalized Diet Plan')),
            ),
          ],
        ),
      ),
    );
  }
}
