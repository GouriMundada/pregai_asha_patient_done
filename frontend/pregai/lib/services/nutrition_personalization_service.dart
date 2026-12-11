import '../models/nutrition_consideration.dart';
import '../models/nutrition_plan.dart';
import '../models/nutrition_profile.dart';
import '../models/patient.dart';
import 'nutrition_rule_engine.dart';

/// Builds educational meal suggestions from a patient's [Patient] record
/// and [NutritionProfile]. The default engine is not clinically validated
/// and does not personalize by trimester or health condition.
class NutritionPersonalizationService {
  final NutritionRuleEngine _engine;

  const NutritionPersonalizationService({
    NutritionRuleEngine engine = const EducationalNutritionRuleEngine(),
  }) : _engine = engine;

  /// [healthConsiderations] remains available for a future engine
  /// integration. The current educational engine does not use it.
  NutritionPlan? buildPlan({
    required Patient patient,
    required NutritionProfile profile,
    List<NutritionConsideration> healthConsiderations = const [],
  }) {
    return _engine.generatePlan(NutritionInput(
      patient: patient,
      profile: profile,
      healthConsiderations: healthConsiderations,
    ));
  }
}
