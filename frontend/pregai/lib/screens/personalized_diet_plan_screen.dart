import 'dart:async';

import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../data/nutrition_store.dart';
import '../models/nutrition_plan.dart';
import '../models/nutrition_profile.dart';
import '../models/patient.dart';
import '../services/nutrition_personalization_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/section_header.dart';
import 'nutrition_preferences_screen.dart';

/// Shows educational meal suggestions for [patient]. These are not
/// clinically validated medical nutrition recommendations and are not
/// personalized by trimester or health condition.
class PersonalizedDietPlanScreen extends StatefulWidget {
  final Patient patient;
  const PersonalizedDietPlanScreen({super.key, required this.patient});

  @override
  State<PersonalizedDietPlanScreen> createState() =>
      _PersonalizedDietPlanScreenState();
}

class _PersonalizedDietPlanScreenState
    extends State<PersonalizedDietPlanScreen> {
  NutritionProfile? _profile;
  bool _loading = true;
  String? _loadError;
  Timer? _syncStatusTimer;

  static const _service = NutritionPersonalizationService();

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    try {
      final profile = await NutritionStore.profileFor(widget.patient.id);
      if (mounted) {
        setState(() => _profile = profile);
        _watchPendingSync(profile);
      }
    } on Exception {
      if (mounted) {
        setState(() => _loadError = AppLanguage.instance.translate(
            'Could not load nutrition preferences from this device.'));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _watchPendingSync(NutritionProfile? profile) {
    _syncStatusTimer?.cancel();
    if (profile == null || profile.syncStatus == 'synced') return;
    _syncStatusTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      final refreshed = await NutritionStore.refreshSyncStatus(widget.patient.id);
      if (!mounted || refreshed == null) return;
      setState(() => _profile = refreshed);
      if (refreshed.syncStatus == 'synced') _syncStatusTimer?.cancel();
    });
  }

  @override
  void dispose() {
    _syncStatusTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    final patient = widget.patient;
    final profile = _profile;
    final plan = profile == null
        ? null
        : _service.buildPlan(patient: patient, profile: profile);

    return Scaffold(
      appBar: AppBar(
          title: Text(
              AppLanguage.instance.translate('🥗 Personalized Diet Plan'))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppMetrics.spaceL),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Header(patient: patient),
              const SizedBox(height: AppMetrics.spaceM),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppMetrics.spaceM),
                decoration: BoxDecoration(
                  color: AppColors.lightPink,
                  borderRadius: BorderRadius.circular(AppMetrics.buttonRadius),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline_rounded,
                        color: AppColors.accentRed, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        AppLanguage.instance.translate(
                            'Educational meal suggestions use selected food preferences. They are not clinically validated medical nutrition recommendations and are not personalized by trimester or health condition.'),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppMetrics.spaceS),
              Text(
                AppLanguage.instance.translate(
                    'These are general pregnancy nutrition suggestions, not a prescription. Check every suggestion against your allergies and restrictions. Ask a qualified healthcare professional about high-risk dietary or medical needs.'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: AppMetrics.spaceL),
              if (_loading)
                const Center(
                    child: Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator()))
              else if (_loadError != null)
                Text(_loadError!,
                    style: const TextStyle(color: AppColors.danger))
              else if (profile == null)
                _SetupPrompt(patient: patient)
              else ...[
                _PreferencesSummaryCard(patient: patient, profile: profile),
                const SizedBox(height: AppMetrics.spaceL),
                if (plan == null)
                  const _EmptyPlanState()
                else
                  _PlanContent(plan: plan),
              ],
              const SizedBox(height: AppMetrics.spaceL),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final Patient patient;
  const _Header({required this.patient});

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppMetrics.spaceL),
      decoration: BoxDecoration(
        gradient: AppColors.primaryGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${AppLanguage.instance.translate('For')} ${patient.name}',
            style: const TextStyle(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            '${AppLanguage.instance.translate('Pregnancy Stage')}: ${patient.gestationalAgeDisplay}',
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.9), fontSize: 14),
          ),
        ],
      ),
    );
  }
}

class _SetupPrompt extends StatelessWidget {
  final Patient patient;
  const _SetupPrompt({required this.patient});

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppMetrics.spaceL),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.tune_rounded, color: AppColors.primary, size: 28),
          const SizedBox(height: AppMetrics.spaceM),
          Text(AppLanguage.instance.translate('Set up nutrition preferences'),
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            AppLanguage.instance.translate(
                'Set your food budget, dietary pattern, and preferences to receive personalized guidance.'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: AppMetrics.spaceM),
          AppButton(
            label:
                AppLanguage.instance.translate("Set Up Nutrition Preferences"),
            icon: Icons.tune_rounded,
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => NutritionPreferencesScreen(patient: patient)),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreferencesSummaryCard extends StatelessWidget {
  final Patient patient;
  final NutritionProfile profile;
  const _PreferencesSummaryCard({required this.patient, required this.profile});

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppMetrics.spaceM),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(AppLanguage.instance.translate('Your Nutrition Preferences'),
                  style: Theme.of(context).textTheme.titleMedium),
              TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) =>
                          NutritionPreferencesScreen(patient: patient)),
                ),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: Text(AppLanguage.instance.translate('Edit')),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Chip(
              avatar: Icon(
                  profile.syncStatus == 'synced'
                      ? Icons.cloud_done_outlined
                      : Icons.cloud_upload_outlined,
                  size: 17),
              label: Text(AppLanguage.instance.translate(
                  profile.syncStatus == 'synced' ? 'Synced' : 'Pending Sync')),
            ),
          ),
          const Divider(height: 20),
          _row(context, 'Budget', profile.budget.label),
          _row(context, 'Dietary Pattern', profile.dietaryPattern.label),
          _row(context, 'Preferred Language', profile.preferredLanguage),
          if (profile.allergies.isNotEmpty)
            _row(context, 'Allergies', profile.allergies),
          if (profile.restrictions.isNotEmpty)
            _row(context, 'Food Restrictions', profile.restrictions),
          if (profile.foodsToAvoid.isNotEmpty)
            _row(context, 'Foods to Avoid', profile.foodsToAvoid),
          _row(
            context,
            'Food Preferences',
            profile.foodPreferences.isEmpty
                ? 'None selected'
                : profile.foodPreferences.join(', '),
          ),
          _row(
            context,
            'Local Availability',
            profile.locallyAvailableFoods.isEmpty
                ? 'None selected'
                : profile.locallyAvailableFoods.join(', '),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
          Expanded(
            child: Text(value, style: Theme.of(context).textTheme.titleMedium),
          ),
        ],
      ),
    );
  }
}

/// Shown when the educational engine cannot generate suggestions,
/// such as when pregnancy timing is missing or the profile belongs to
/// a different patient.
class _EmptyPlanState extends StatelessWidget {
  const _EmptyPlanState();

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppMetrics.spaceL),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
        border: Border.all(color: AppColors.lightPink, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.hourglass_empty_rounded,
              color: AppColors.greyText, size: 28),
          const SizedBox(height: AppMetrics.spaceM),
          Text(
            AppLanguage.instance.translate(
                'Meal suggestions are not available for this record yet.'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          Text(
            AppLanguage.instance.translate(
                'Check that pregnancy timing is recorded and that these preferences belong to this patient. Your saved preferences are unchanged.'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}

class _PlanContent extends StatelessWidget {
  final NutritionPlan plan;
  const _PlanContent({required this.plan});

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
            title: AppLanguage.instance.translate("Meal Suggestions"),
            icon: Icons.restaurant_menu_rounded),
        ...plan.mealSuggestions.map((rec) => Padding(
              padding: const EdgeInsets.only(bottom: AppMetrics.spaceM),
              child: _RecommendationCard(recommendation: rec),
            )),
        if (plan.locallyAvailableOptions.isNotEmpty) ...[
          const SizedBox(height: AppMetrics.spaceM),
          SectionHeader(
              title:
                  AppLanguage.instance.translate("Locally Available Options"),
              icon: Icons.storefront_outlined),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: plan.locallyAvailableOptions
                .map((food) => Chip(
                      avatar: const Icon(Icons.check_circle,
                          size: 16, color: AppColors.success),
                      label: Text(food),
                      backgroundColor: AppColors.lightPink,
                    ))
                .toList(),
          ),
        ],
      ],
    );
  }
}

class _RecommendationCard extends StatelessWidget {
  final NutritionRecommendation recommendation;
  const _RecommendationCard({required this.recommendation});

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppMetrics.spaceM),
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(AppMetrics.cardRadius),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            recommendation.mealContext,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(color: AppColors.primary),
          ),
          const SizedBox(height: 4),
          Text(recommendation.suggestion,
              style: Theme.of(context).textTheme.bodyLarge),
          if (recommendation.affordableAlternative != null) ...[
            const SizedBox(height: 8),
            Text(
              AppLanguage.instance.translate(
                  '${AppLanguage.instance.translate('Affordable alternative:')} ${recommendation.affordableAlternative}'),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
          const Divider(height: 20),
          Text(
            AppLanguage.instance.translate('Why this was suggested'),
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(recommendation.explanation,
              style: Theme.of(context).textTheme.bodyMedium),
        ],
      ),
    );
  }
}
