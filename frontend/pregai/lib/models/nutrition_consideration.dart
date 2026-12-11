/// Optional structured context reserved for future nutrition-engine
/// integrations. The current educational engine ignores these values.
class NutritionConsideration {
  final String code;
  final String title;
  final String description;

  const NutritionConsideration({
    required this.code,
    required this.title,
    required this.description,
  });
}
