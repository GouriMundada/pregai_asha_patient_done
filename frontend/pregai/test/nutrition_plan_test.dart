import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pregai/data/nutrition_store.dart';
import 'package:pregai/data/patient_repository.dart';
import 'package:pregai/models/nutrition_plan.dart';
import 'package:pregai/models/nutrition_profile.dart';
import 'package:pregai/models/patient.dart';
import 'package:pregai/services/nutrition_personalization_service.dart';
import 'package:pregai/screens/nutrition_preferences_screen.dart';

class _MemoryPatientRepository extends PatientRepository {
  final Map<String, Map<String, Object?>> rows = {};

  @override
  Future<Map<String, Object?>?> getNutritionPreference(
          String patientId) async =>
      rows[patientId];

  @override
  Future<void> saveNutritionPreference(Map<String, Object?> values) async {
    rows[values['patient_id']! as String] = Map.of(values);
  }
}

Patient _patient({int gestationalAge = 21}) => Patient(
      id: 'patient-1',
      name: 'Example Patient',
      age: 26,
      phone: '0000000000',
      address: 'Example locality',
      lmp: '2026-01-01',
      gestationalAge: gestationalAge,
      edd: '2026-10-08',
      lastAncVisit: 'Not recorded',
      systolicBP: 110,
      diastolicBP: 70,
      weight: 58,
      hemoglobin: 11.5,
      bloodGlucose: 90,
      riskLevel: RiskLevel.low,
    );

void main() {
  late _MemoryPatientRepository repository;

  setUp(() {
    repository = _MemoryPatientRepository();
    NutritionStore.useRepositoryForTesting(repository);
  });

  test('saves and reloads preferences for the same patient', () async {
    final savedAt = DateTime.utc(2026, 6, 1);
    final profile = NutritionProfile(
      patientId: 'patient-1',
      budget: FoodBudget.medium,
      dietaryPattern: DietaryPattern.vegetarian,
      foodPreferences: const ['Millets (Jowar/Bajra)', 'Leafy Greens'],
      locallyAvailableFoods: const ['Millets (Jowar/Bajra)', 'Rice'],
      updatedAt: savedAt,
    );

    await NutritionStore.save(profile);
    expect(repository.rows['patient-1']!['sync_status'], 'pending');

    // Clear the in-memory cache so the read is restored from the repository.
    NutritionStore.useRepositoryForTesting(repository);
    final restored = await NutritionStore.profileFor('patient-1');

    expect(restored, isNotNull);
    expect(restored!.budget, FoodBudget.medium);
    expect(restored.dietaryPattern, DietaryPattern.vegetarian);
    expect(restored.foodPreferences, profile.foodPreferences);
    expect(restored.locallyAvailableFoods, profile.locallyAvailableFoods);
    expect(restored.syncStatus, 'pending');
    expect(restored.updatedAt, savedAt);
    expect(await NutritionStore.profileFor('another-patient'), isNull);
  });

  testWidgets('patient can select dietary preference and save offline',
      (tester) async {
    await tester.pumpWidget(
        MaterialApp(home: NutritionPreferencesScreen(patient: _patient())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Low').first);
    await tester.ensureVisible(find.text('Vegan'));
    await tester.tap(find.text('Vegan'));
    await tester.ensureVisible(find.byType(TextField).first);
    await tester.enterText(find.byType(TextField).first, 'peanuts');
    await tester.ensureVisible(find.text('Save Preferences'));
    await tester.tap(find.text('Save Preferences'));
    await tester.pumpAndSettle();
    expect(repository.rows['patient-1']!['dietary_pattern'], 'vegan');
    expect(repository.rows['patient-1']!['allergies'], 'peanuts');
    expect(repository.rows['patient-1']!['sync_status'], 'pending');
  });

  test('keeps allergy and avoidance details with the patient profile',
      () async {
    final profile = NutritionProfile(
      patientId: 'patient-1',
      budget: FoodBudget.medium,
      dietaryPattern: DietaryPattern.vegan,
      allergies: 'peanut',
      restrictions: 'vegan',
      foodsToAvoid: 'milk',
      preferredLanguage: 'Hindi',
      updatedAt: DateTime.utc(2026, 6, 1),
    );
    await NutritionStore.save(profile);
    NutritionStore.useRepositoryForTesting(repository);
    final restored = await NutritionStore.profileFor('patient-1');
    expect(restored!.dietaryPattern, DietaryPattern.vegan);
    expect(restored.allergies, 'peanut');
    expect(restored.foodsToAvoid, 'milk');
    expect(restored.preferredLanguage, 'Hindi');
  });

  test('generates educational meal suggestions from saved preferences',
      () async {
    final profile = NutritionProfile(
      patientId: 'patient-1',
      budget: FoodBudget.low,
      dietaryPattern: DietaryPattern.vegetarian,
      foodPreferences: const ['Millets (Jowar/Bajra)', 'Lentils (Dal)'],
      locallyAvailableFoods: const [
        'Millets (Jowar/Bajra)',
        'Lentils (Dal)',
        'Seasonal Fruits',
      ],
      updatedAt: DateTime.utc(2026, 6, 1),
    );

    final NutritionPlan? plan = const NutritionPersonalizationService()
        .buildPlan(patient: _patient(), profile: profile);

    expect(plan, isNotNull);
    expect(plan!.patientId, 'patient-1');
    expect(plan.budgetCategory, FoodBudget.low);
    expect(plan.dietaryPattern, DietaryPattern.vegetarian);
    expect(plan.mealSuggestions, hasLength(5));
    expect(plan.mealSuggestions.map((meal) => meal.mealContext), [
      'Breakfast',
      'Mid-Morning Snack',
      'Lunch',
      'Evening Snack',
      'Dinner',
    ]);
    expect(plan.mealSuggestions.first.suggestion, contains('Millets'));
    expect(plan.mealSuggestions.first.affordableAlternative, isNotNull);
    expect(plan.locallyAvailableOptions, profile.locallyAvailableFoods);
  });

  test('excludes known allergen foods and dairy from vegan suggestions', () {
    final profile = NutritionProfile(
      patientId: 'patient-1',
      budget: FoodBudget.low,
      dietaryPattern: DietaryPattern.vegan,
      allergies: 'peanuts',
      foodPreferences: const ['Groundnuts', 'Milk & Dairy', 'Lentils (Dal)'],
      locallyAvailableFoods: const [
        'Groundnuts',
        'Milk & Dairy',
        'Lentils (Dal)'
      ],
      updatedAt: DateTime.utc(2026, 6, 1),
    );
    final plan = const NutritionPersonalizationService()
        .buildPlan(patient: _patient(), profile: profile)!;
    final allSuggestions =
        plan.mealSuggestions.map((item) => item.suggestion).join(' ');
    expect(allSuggestions, isNot(contains('Groundnuts')));
    expect(allSuggestions, isNot(contains('Milk & Dairy')));
  });
}
