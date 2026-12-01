import 'package:flutter/material.dart';

import '../../data/repositories/settings_repository.dart';

/// Languages the app will offer. Only English is translated so far.
enum AppLanguage { english, polish }

/// App-wide settings chosen on the profile screen.
///
/// Created once in `main.dart`, above [MaterialApp], so that changing the
/// theme here recolours every screen at once. The choices are saved on the
/// device and come back on the next start.
class SettingsViewModel extends ChangeNotifier {
  SettingsViewModel(this._repository)
    : _themeMode =
          _byName(ThemeMode.values, _repository.read(_themeKey)) ??
          ThemeMode.system,
      _language =
          _byName(AppLanguage.values, _repository.read(_languageKey)) ??
          AppLanguage.english;

  final SettingsRepository _repository;

  static const _themeKey = 'themeMode';
  static const _languageKey = 'language';

  ThemeMode _themeMode;
  ThemeMode get themeMode => _themeMode;

  AppLanguage _language;
  AppLanguage get language => _language;

  void setThemeMode(ThemeMode mode) {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    _save(_themeKey, mode.name);
  }

  void setLanguage(AppLanguage language) {
    if (language == _language) return;
    _language = language;
    notifyListeners();
    _save(_languageKey, language.name);
  }

  /// The choice already applies; if saving fails it only lasts until the
  /// app closes, which is not worth an error message.
  Future<void> _save(String key, String value) async {
    try {
      await _repository.write(key, value);
    } catch (e) {
      debugPrint('Could not save $key: $e');
    }
  }

  /// The value of [values] called [name], or null for a missing or unknown
  /// name (e.g. saved by an older version of the app).
  static T? _byName<T extends Enum>(List<T> values, String? name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}
