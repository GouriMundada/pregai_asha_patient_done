import 'dart:async';
import 'package:flutter/material.dart';
import '../localization/app_language.dart';
import '../data/dummy_data.dart';
import '../data/nutrition_store.dart';
import '../models/nutrition_profile.dart';
import '../models/patient.dart';
import '../theme/app_theme.dart';
import '../widgets/app_button.dart';
import '../widgets/section_header.dart';
import 'personalized_diet_plan_screen.dart';

/// Where a patient (or a health worker, on a patient's behalf) enters
/// the inputs that make nutrition guidance personal: food budget,
/// dietary pattern, food preferences, and local food availability.
///
/// The selected inputs are saved to [NutritionStore] under [patient]'s own ID
/// and used by the current educational suggestion engine. The engine only
/// checks that gestational age is present; it does not personalize by trimester,
/// ANC values, or health condition.
class NutritionPreferencesScreen extends StatefulWidget {
  final Patient patient;
  const NutritionPreferencesScreen({super.key, required this.patient});

  @override
  State<NutritionPreferencesScreen> createState() =>
      _NutritionPreferencesScreenState();
}

class _NutritionPreferencesScreenState
    extends State<NutritionPreferencesScreen> {
  FoodBudget? _budget;
  DietaryPattern? _dietaryPattern;
  final Set<String> _foodPreferences = {};
  final Set<String> _locallyAvailableFoods = {};
  final _allergies = TextEditingController();
  final _restrictions = TextEditingController();
  final _foodsToAvoid = TextEditingController();
  String _preferredLanguage = 'English';
  static const _languages = [
    'English',
    'Hindi',
    'Marathi',
  ];

  String? _errorText;
  bool _isSaving = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadExisting());
  }

  Future<void> _loadExisting() async {
    try {
      final existing = await NutritionStore.profileFor(widget.patient.id);
      if (existing != null && mounted) {
        setState(() {
          _budget = existing.budget;
          _dietaryPattern = existing.dietaryPattern;
          _foodPreferences.addAll(existing.foodPreferences);
          _locallyAvailableFoods.addAll(existing.locallyAvailableFoods);
          _allergies.text = existing.allergies;
          _restrictions.text = existing.restrictions;
          _foodsToAvoid.text = existing.foodsToAvoid;
          _preferredLanguage = _languages.contains(existing.preferredLanguage)
              ? existing.preferredLanguage
              : 'English';
        });
      }
    } on Exception {
      if (mounted) {
        setState(() =>
            _errorText = 'Could not load saved preferences from this device.');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _save() async {
    // Budget and dietary pattern are required — without them the rule
    // engine has nothing to personalize against. Food preferences and
    // local availability are optional refinements.
    if (_budget == null || _dietaryPattern == null) {
      setState(() => _errorText =
          'Please select a food budget and dietary pattern to continue.');
      return;
    }

    setState(() {
      _errorText = null;
      _isSaving = true;
    });
    try {
      await NutritionStore.save(NutritionProfile(
        patientId: widget.patient.id,
        budget: _budget!,
        dietaryPattern: _dietaryPattern!,
        foodPreferences: _foodPreferences.toList(),
        locallyAvailableFoods: _locallyAvailableFoods.toList(),
        allergies: _allergies.text.trim(),
        restrictions: _restrictions.text.trim(),
        foodsToAvoid: _foodsToAvoid.text.trim(),
        preferredLanguage: _preferredLanguage,
        updatedAt: DateTime.now(),
      ));
    } catch (_) {
      if (mounted) setState(() => _isSaving = false);
      if (mounted) {
        setState(() => _errorText =
            'Could not save nutrition preferences on this device. Please try again.');
      }
      return;
    }

    if (!mounted) return;
    setState(() => _isSaving = false);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(
              AppLanguage.instance.translate('Nutrition preferences saved.'))),
    );
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
          builder: (_) => PersonalizedDietPlanScreen(patient: widget.patient)),
    );
  }

  @override
  void dispose() {
    _allergies.dispose();
    _restrictions.dispose();
    _foodsToAvoid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AppLanguageScope.maybeOf(context);
    return Scaffold(
      appBar: AppBar(
          title: Text(AppLanguage.instance.translate('Nutrition Preferences'))),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.all(AppMetrics.spaceL),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${AppLanguage.instance.translate('For')} ${widget.patient.name}',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      AppLanguage.instance.translate(
                          'Tell us about your food situation so your guidance can be personalized.'),
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: AppMetrics.spaceL),
                    SectionHeader(
                        title: AppLanguage.instance.translate("Food Budget"),
                        icon: Icons.currency_rupee_rounded),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: FoodBudget.values.map((budget) {
                        final selected = _budget == budget;
                        return ChoiceChip(
                          label: Text(budget.label),
                          selected: selected,
                          showCheckmark: false,
                          selectedColor: AppColors.primary,
                          labelStyle: TextStyle(
                            color:
                                selected ? AppColors.white : AppColors.darkText,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) => setState(() => _budget = budget),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: AppMetrics.spaceL),
                    SectionHeader(
                        title: AppLanguage.instance
                            .translate('Preferred Language'),
                        icon: Icons.language_rounded),
                    DropdownButtonFormField<String>(
                      initialValue: _languages.contains(_preferredLanguage)
                          ? _preferredLanguage
                          : 'English',
                      items: _languages
                          .map((value) => DropdownMenuItem(
                              value: value, child: Text(value)))
                          .toList(),
                      onChanged: (value) => setState(
                          () => _preferredLanguage = value ?? 'English'),
                    ),
                    const SizedBox(height: AppMetrics.spaceL),
                    SectionHeader(
                        title: AppLanguage.instance
                            .translate('Allergies and Food Restrictions'),
                        icon: Icons.warning_amber_rounded),
                    TextField(
                      controller: _allergies,
                      decoration: InputDecoration(
                          labelText: AppLanguage.instance
                              .translate('Allergies (comma separated)')),
                    ),
                    TextField(
                      controller: _restrictions,
                      decoration: InputDecoration(
                          labelText: AppLanguage.instance.translate(
                              'Food restrictions (comma separated)')),
                    ),
                    TextField(
                      controller: _foodsToAvoid,
                      decoration: InputDecoration(
                          labelText: AppLanguage.instance
                              .translate('Foods to avoid (comma separated)')),
                    ),
                    const SizedBox(height: AppMetrics.spaceL),
                    SectionHeader(
                        title:
                            AppLanguage.instance.translate("Dietary Pattern"),
                        icon: Icons.restaurant_outlined),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: DietaryPattern.values.map((pattern) {
                        final selected = _dietaryPattern == pattern;
                        return ChoiceChip(
                          label: Text(pattern.label),
                          selected: selected,
                          showCheckmark: false,
                          selectedColor: AppColors.primary,
                          labelStyle: TextStyle(
                            color:
                                selected ? AppColors.white : AppColors.darkText,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) =>
                              setState(() => _dietaryPattern = pattern),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: AppMetrics.spaceL),
                    SectionHeader(
                      title: AppLanguage.instance.translate("Food Preferences"),
                      subtitle: AppLanguage.instance
                          .translate("Select foods you like or prefer"),
                      icon: Icons.favorite_outline_rounded,
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: DummyData.nutritionFoodOptions.map((food) {
                        final selected = _foodPreferences.contains(food);
                        return FilterChip(
                          label: Text(food),
                          selected: selected,
                          showCheckmark: false,
                          avatar: selected
                              ? const Icon(Icons.check_circle,
                                  size: 18, color: Colors.white)
                              : null,
                          onSelected: (value) {
                            setState(() {
                              if (value) {
                                _foodPreferences.add(food);
                              } else {
                                _foodPreferences.remove(food);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: AppMetrics.spaceL),
                    SectionHeader(
                      title: AppLanguage.instance
                          .translate("Local Food Availability"),
                      subtitle: AppLanguage.instance
                          .translate("Select foods commonly available to you"),
                      icon: Icons.storefront_outlined,
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: DummyData.nutritionFoodOptions.map((food) {
                        final selected = _locallyAvailableFoods.contains(food);
                        return FilterChip(
                          label: Text(food),
                          selected: selected,
                          showCheckmark: false,
                          avatar: selected
                              ? const Icon(Icons.check_circle,
                                  size: 18, color: Colors.white)
                              : null,
                          onSelected: (value) {
                            setState(() {
                              if (value) {
                                _locallyAvailableFoods.add(food);
                              } else {
                                _locallyAvailableFoods.remove(food);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    if (_errorText != null) ...[
                      const SizedBox(height: AppMetrics.spaceM),
                      Text(
                        _errorText!,
                        style: const TextStyle(
                            color: AppColors.danger,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: AppMetrics.spaceXL),
                    AppButton(
                      label: AppLanguage.instance.translate("Save Preferences"),
                      icon: Icons.save_outlined,
                      isLoading: _isSaving,
                      onPressed: _save,
                    ),
                    const SizedBox(height: AppMetrics.spaceL),
                  ],
                ),
              ),
      ),
    );
  }
}
