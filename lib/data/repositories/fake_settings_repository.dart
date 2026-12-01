import 'dart:math';

import 'settings_repository.dart';

/// [SettingsRepository] in memory: forgets everything when the app closes.
///
/// [failureRate] makes [write] fail (0.0 never, 1.0 always), to test what
/// happens when the device storage does.
class FakeSettingsRepository implements SettingsRepository {
  FakeSettingsRepository({
    Map<String, String> values = const {},
    this.delay = Duration.zero,
    this.failureRate = 0,
    Random? random,
  }) : _values = {...values},
       _random = random ?? Random();

  final Map<String, String> _values;
  final Duration delay;
  final double failureRate;
  final Random _random;

  @override
  String? read(String key) => _values[key];

  @override
  Future<void> write(String key, String value) async {
    await Future<void>.delayed(delay);
    if (_random.nextDouble() < failureRate) {
      throw StateError('Could not save the setting "$key"');
    }
    _values[key] = value;
  }
}
