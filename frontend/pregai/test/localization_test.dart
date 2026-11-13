import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pregai/localization/app_language.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await AppLanguage.instance.setLanguage('English');
  });

  test('core maternal care and synchronization labels have Hindi translations',
      () async {
    await AppLanguage.instance.setLanguage('Hindi');
    await AppLanguage.instance.loadLanguage();
    expect(AppLanguage.instance.language, 'Hindi');
    const keys = [
      'Clinical Monitoring Dashboard',
      'Patient Registration',
      'Patient Records',
      'Pregnancy Information',
      'Add Pregnancy Information',
      'ANC Entry',
      'Risk Assessment',
      'Data Synchronization',
      'Settings',
      'Please fill in all required fields.',
      'ANC visit saved on this device. Sync is pending.',
      'Signed in as',
    ];

    for (final key in keys) {
      final translated = AppLanguage.instance.translate(key);
      expect(translated, isNot(key), reason: 'Missing Hindi value for $key');
      expect(translated, isNot(contains('?')),
          reason: 'Corrupted Hindi value for $key');
      expect(translated, isNot(contains('à¤')),
          reason: 'Mojibake detected for $key');
    }
  });
}
