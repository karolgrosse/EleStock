import 'package:elestock/data/repositories/shared_preferences_settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads what an earlier start of the app saved', () async {
    SharedPreferences.setMockInitialValues({'settings.themeMode': 'dark'});

    final repo = await SharedPreferencesSettingsRepository.open();

    expect(repo.read('themeMode'), 'dark');
    expect(repo.read('language'), isNull);
  });

  test('saves under its own prefix, so keys never clash', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = await SharedPreferencesSettingsRepository.open();

    await repo.write('language', 'polish');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('settings.language'), 'polish');
    expect(repo.read('language'), 'polish');
  });
}
