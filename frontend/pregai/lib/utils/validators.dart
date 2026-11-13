import '../localization/app_language.dart';

/// Shared validators for personal and clinical forms. Clinical alert
/// thresholds are kept in the documented rule engine, not in form checks.
class Validators {
  Validators._();

  static String _translate(String message) =>
      AppLanguage.instance.translate(message);

  static const int patientAgeMin = 10;
  static const int patientAgeMax = 60;
  static const int maxGestationalAgeWeeks = 42;

  static String? requiredText(String label, String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? _translate('$label is required') : null;
  }

  static String? personName(String? value, {String label = 'Name'}) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return _translate('$label is required');
    if (!trimmed.runes.any((rune) =>
        String.fromCharCode(rune).toLowerCase() !=
        String.fromCharCode(rune).toUpperCase())) {
      return _translate('$label must contain letters');
    }
    if (trimmed.length > 200) {
      return _translate('$label must be 200 characters or fewer');
    }
    return null;
  }

  static String? Function(String?) wholeNumber(
    String label, {
    required int min,
    required int max,
    bool required = true,
  }) =>
      (value) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) {
          return required ? _translate('$label is required') : null;
        }
        if (!RegExp(r'^\d+$').hasMatch(text)) {
          return _translate('Enter a whole number for $label');
        }
        final parsed = int.tryParse(text);
        if (parsed == null || parsed < min || parsed > max) {
          return _translate('$label must be between $min and $max');
        }
        return null;
      };

  static String? indianMobile(String? value, {String label = 'Phone number'}) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return _translate('$label is required');
    return RegExp(r'^[6-9][0-9]{9}$').hasMatch(text)
        ? null
        : _translate('$label must be 10 digits and start with 6-9');
  }

  static String? email(String? value, {bool required = false}) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return required ? _translate('Email is required') : null;
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)
        ? null
        : _translate('Enter a valid email address');
  }

  static String? Function(String?) measurement(
    String label, {
    bool required = true,
    bool allowZero = false,
    bool integerOnly = false,
  }) =>
      (value) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) {
          return required ? _translate('$label is required') : null;
        }
        final parsed = integerOnly ? int.tryParse(text) : double.tryParse(text);
        if (parsed == null ||
            !RegExp(integerOnly ? r'^\d+$' : r'^\d+(\.\d+)?$').hasMatch(text)) {
          return _translate(
              'Enter a valid ${integerOnly ? 'whole number' : 'measurement'} for $label');
        }
        if (parsed < 0 || (!allowZero && parsed == 0)) {
          return _translate(
              '$label must be ${allowZero ? 'zero or greater' : 'greater than zero'}');
        }
        return null;
      };

  /// Backwards-compatible numeric validator for forms being migrated.
  static String? Function(String?) numeric(String label,
      {bool required = true}) {
    return measurement(label, required: required, allowZero: true);
  }
}
