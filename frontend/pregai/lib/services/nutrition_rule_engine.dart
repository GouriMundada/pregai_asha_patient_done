import '../models/nutrition_consideration.dart';
import '../models/nutrition_plan.dart';
import '../models/nutrition_profile.dart';
import '../models/patient.dart';

class NutritionInput {
  final Patient patient;
  final NutritionProfile profile;
  final List<NutritionConsideration> healthConsiderations;

  const NutritionInput({
    required this.patient,
    required this.profile,
    this.healthConsiderations = const [],
  });
}

abstract class NutritionRuleEngine {
  NutritionPlan? generatePlan(NutritionInput input);
}

class EducationalNutritionRuleEngine implements NutritionRuleEngine {
  const EducationalNutritionRuleEngine();

  static const _nonVegetarianFoods = {'Eggs', 'Fish', 'Chicken'};

  @override
  NutritionPlan? generatePlan(NutritionInput input) {
    final patient = input.patient;
    final profile = input.profile;

    if (profile.patientId != patient.id || patient.gestationalAge <= 0) {
      return null;
    }

    final vegetarian = profile.dietaryPattern == DietaryPattern.vegetarian;

    bool allowed(String food) =>
        !vegetarian || !_nonVegetarianFoods.contains(food);

    final preferences = profile.foodPreferences.where(allowed).toList();
    final available = profile.locallyAvailableFoods.where(allowed).toList();

    // Foods the patient both prefers and can access are the strongest match.
    final matched = preferences.where(available.contains).toList();

    // Prefer selected local foods; if none were selected, use preferred foods.
    final candidates = <String>[
      ...matched,
      ...available.where((food) => !matched.contains(food)),
      ...preferences.where((food) => !matched.contains(food)),
    ];

    // Remove duplicates while preserving the patient's selection order.
    final foods = candidates.toSet().toList();

    String choose(
      List<String> category,
      String fallback,
    ) {
      for (final food in foods) {
        if (category.contains(food)) return food;
      }
      return fallback;
    }

    final grain = choose(
      ['Millets (Jowar/Bajra)', 'Wheat', 'Rice'],
      'Rice',
    );
    final protein = choose(
      [
        'Lentils (Dal)',
        'Milk & Dairy',
        'Groundnuts',
        if (!vegetarian) 'Eggs',
        if (!vegetarian) 'Chicken',
        if (!vegetarian) 'Fish'
      ],
      'Lentils (Dal)',
    );
    final vegetables = choose(
      ['Leafy Greens', 'Seasonal Vegetables'],
      'Seasonal Vegetables',
    );
    final fruit = choose(
      ['Seasonal Fruits'],
      'Seasonal Fruits',
    );
    final snack = choose(
      [
        'Milk & Dairy',
        'Groundnuts',
        'Seasonal Fruits',
        'Lentils (Dal)',
        if (!vegetarian) 'Eggs'
      ],
      'Seasonal Fruits',
    );

    final lowBudget = profile.budget == FoodBudget.low;
    final mediumBudget = profile.budget == FoodBudget.medium;

    final suggestions = <NutritionRecommendation>[
      NutritionRecommendation(
        mealContext: 'Breakfast',
        suggestion: '$grain porridge or flatbread with $protein if available.',
        affordableAlternative:
            lowBudget ? 'Homemade rice or millet porridge.' : null,
        explanation:
            'Uses foods selected in your preferences or local availability where possible.',
      ),
      NutritionRecommendation(
        mealContext: 'Mid-Morning',
        suggestion: 'A serving of $fruit, washed thoroughly before eating.',
        affordableAlternative:
            lowBudget ? 'Choose an affordable seasonal fruit.' : null,
        explanation: 'Seasonal fruit can add variety and fibre to your meals.',
      ),
      NutritionRecommendation(
        mealContext: 'Lunch',
        suggestion: '$grain with $protein and $vegetables.',
        affordableAlternative: lowBudget || mediumBudget
            ? 'Rice or roti with dal and seasonal vegetables.'
            : null,
        explanation:
            'Combines a grain, a protein-containing food, and vegetables.',
      ),
      NutritionRecommendation(
        mealContext: 'Evening Snack',
        suggestion: '$snack as a snack, if suitable for you.',
        affordableAlternative: lowBudget
            ? 'A small serving of roasted groundnuts, if tolerated.'
            : null,
        explanation:
            'Choose foods that suit your dietary needs and any allergies.',
      ),
      NutritionRecommendation(
        mealContext: 'Dinner',
        suggestion: '$grain with $protein and $vegetables.',
        affordableAlternative:
            lowBudget ? 'Dal, seasonal vegetables, and rice or roti.' : null,
        explanation:
            'A varied meal can help provide energy and different nutrients.',
      ),
    ];

    return NutritionPlan(
      patientId: patient.id,
      generatedForGestationalAge: patient.gestationalAge,
      budgetCategory: profile.budget,
      dietaryPattern: profile.dietaryPattern,
      mealSuggestions: suggestions,
      // Only show foods actually selected as locally available.
      locallyAvailableOptions: available.toSet().toList(),
      generatedAt: DateTime.now(),
    );
  }
}

class UnconnectedNutritionRuleEngine implements NutritionRuleEngine {
  const UnconnectedNutritionRuleEngine();

  @override
  NutritionPlan? generatePlan(NutritionInput input) => null;
}
