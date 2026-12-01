import 'package:shared_preferences/shared_preferences.dart';

import 'settings_repository.dart';

/// [SettingsRepository] on the platform's key–value storage
/// (SharedPreferences on Android, NSUserDefaults on iOS and macOS,
/// localStorage on the web).
class SharedPreferencesSettingsRepository implements SettingsRepository {
  SharedPreferencesSettingsRepository._(this._prefs);

  /// Loads the saved values. Call once, in `main.dart`, before `runApp`.
  static Future<SharedPreferencesSettingsRepository> open() async =>
      SharedPreferencesSettingsRepository._(
        await SharedPreferences.getInstance(),
      );

  final SharedPreferences _prefs;

  /// Every key gets this prefix, so ours never clash with a package's.
  static const _prefix = 'settings.';

  @override
  String? read(String key) => _prefs.getString('$_prefix$key');

  @override
  Future<void> write(String key, String value) async {
    final saved = await _prefs.setString('$_prefix$key', value);
    if (!saved) throw StateError('Could not save the setting "$key"');
  }
}
