/// Food budget category selected by the patient/health worker.
/// It only selects educational meal-suggestion alternatives and has
/// no medical meaning.
enum FoodBudget { low, medium, higher }

extension FoodBudgetX on FoodBudget {
  String get label {
    switch (this) {
      case FoodBudget.low:
        return 'Low';
      case FoodBudget.medium:
        return 'Medium';
      case FoodBudget.higher:
        return 'Higher';
    }
  }
}

/// Dietary pattern. Kept to the two categories the project currently
/// specifies; extend this enum (not a free-text field) if the team's
/// nutrition rule set later requires more.
enum DietaryPattern { vegetarian, nonVegetarian, vegan, other }

extension DietaryPatternX on DietaryPattern {
  String get label {
    switch (this) {
      case DietaryPattern.vegetarian:
        return 'Vegetarian';
      case DietaryPattern.nonVegetarian:
        return 'Non-vegetarian';
      case DietaryPattern.vegan:
        return 'Vegan';
      case DietaryPattern.other:
        return 'Other';
    }
  }
}

/// A patient's educational meal-suggestion inputs. These structured
/// preferences are not medical conclusions and belong to exactly one
/// [patientId]. See NutritionStore for local persistence.
class NutritionProfile {
  final String patientId;
  final FoodBudget budget;
  final DietaryPattern dietaryPattern;

  /// Foods the patient likes/prefers, as structured category values
  /// (see DummyData.nutritionFoodOptions) — never free text, so the
  /// educational engine can match against a known vocabulary.
  final List<String> foodPreferences;

  /// Foods commonly available/affordable to the patient locally —
  /// same structured vocabulary as [foodPreferences].
  final List<String> locallyAvailableFoods;
  final String allergies;
  final String restrictions;
  final String foodsToAvoid;
  final String preferredLanguage;
  final String syncStatus;

  final DateTime updatedAt;

  const NutritionProfile({
    required this.patientId,
    required this.budget,
    required this.dietaryPattern,
    this.foodPreferences = const [],
    this.locallyAvailableFoods = const [],
    this.allergies = '',
    this.restrictions = '',
    this.foodsToAvoid = '',
    this.preferredLanguage = 'English',
    this.syncStatus = 'pending',
    required this.updatedAt,
  });

  NutritionProfile copyWith({
    FoodBudget? budget,
    DietaryPattern? dietaryPattern,
    List<String>? foodPreferences,
    List<String>? locallyAvailableFoods,
    String? allergies,
    String? restrictions,
    String? foodsToAvoid,
    String? preferredLanguage,
    String? syncStatus,
    DateTime? updatedAt,
  }) {
    return NutritionProfile(
      patientId: patientId,
      budget: budget ?? this.budget,
      dietaryPattern: dietaryPattern ?? this.dietaryPattern,
      foodPreferences: foodPreferences ?? this.foodPreferences,
      locallyAvailableFoods:
          locallyAvailableFoods ?? this.locallyAvailableFoods,
      allergies: allergies ?? this.allergies,
      restrictions: restrictions ?? this.restrictions,
      foodsToAvoid: foodsToAvoid ?? this.foodsToAvoid,
      preferredLanguage: preferredLanguage ?? this.preferredLanguage,
      syncStatus: syncStatus ?? this.syncStatus,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
