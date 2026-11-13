import 'dart:convert';

import '../models/nutrition_profile.dart';
import 'patient_repository.dart';

/// Persists patient-specific nutrition preferences in the local SQLite store.
/// Preferences stay on this device; they are not reported as cloud-synced.
class NutritionStore {
  NutritionStore._();

  static final PatientRepository _repository = PatientRepository();
  static final Map<String, NutritionProfile> _profilesByPatientId = {};

  static Future<NutritionProfile?> profileFor(String patientId) async {
    final cached = _profilesByPatientId[patientId];
    if (cached != null) return cached;
    final row = await _repository.getNutritionPreference(patientId);
    if (row == null) return null;
    final profile = NutritionProfile(
      patientId: patientId,
      budget: FoodBudget.values.firstWhere(
          (value) => value.name == row['budget_category'],
          orElse: () => FoodBudget.low),
      dietaryPattern: DietaryPattern.values.firstWhere(
          (value) => value.name == row['dietary_pattern'],
          orElse: () => DietaryPattern.vegetarian),
      foodPreferences: _decodeList(row['food_preferences']),
      locallyAvailableFoods: _decodeList(row['locally_available_foods']),
      updatedAt: DateTime.tryParse(row['updated_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
    _profilesByPatientId[patientId] = profile;
    return profile;
  }

  static List<String> _decodeList(Object? value) {
    try {
      final decoded = jsonDecode(value?.toString() ?? '[]');
      return decoded is List ? decoded.whereType<String>().toList() : const [];
    } on FormatException {
      return const [];
    }
  }

  static Future<void> save(NutritionProfile profile) async {
    final updatedAt = profile.updatedAt.toUtc().toIso8601String();
    await _repository.saveNutritionPreference({
      'patient_id': profile.patientId,
      'budget_category': profile.budget.name,
      'daily_budget_inr': null,
      'budget_period': 'daily',
      'dietary_pattern': profile.dietaryPattern.name,
      'allergies': jsonEncode(const <String>[]),
      'restrictions': jsonEncode(const <String>[]),
      'food_preferences': jsonEncode(profile.foodPreferences),
      'locally_available_foods': jsonEncode(profile.locallyAvailableFoods),
      'updated_at': updatedAt,
      'sync_status': 'local_only',
    });
    _profilesByPatientId[profile.patientId] = profile;
  }
}
