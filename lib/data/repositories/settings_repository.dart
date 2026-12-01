/// Small values saved on this device only, such as the theme and the
/// language. They are not synced: every device keeps its own.
///
/// Values are strings; the settings view model decides what they mean.
abstract interface class SettingsRepository {
  /// The value saved under [key], or null if there is none. Answers at once:
  /// implementations load everything when they are created.
  String? read(String key);

  /// Saves [value] under [key].
  ///
  /// Throws when the device storage fails.
  Future<void> write(String key, String value);
}
