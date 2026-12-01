/// Defensive readers for JSON maps, used by the models' `fromJson`.
///
/// Every reader throws a [FormatException] naming the field when it is
/// missing or has the wrong type, so one bad row fails with a clear message
/// instead of a `TypeError` deep inside a list.
library;

String readString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw FormatException('Expected "$key" to be a string, got $value');
}

String? readOptionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null || value is String) return value as String?;
  throw FormatException('Expected "$key" to be a string or null, got $value');
}

/// Reads a whole number. Accepts `4` and `4.0` (JSON from some backends),
/// rejects `4.5`.
int readInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) return value;
  if (value is num && value == value.roundToDouble()) return value.toInt();
  throw FormatException('Expected "$key" to be a whole number, got $value');
}

/// Reads an ISO 8601 date and returns it in local time, the way the rest of
/// the app creates dates.
DateTime readDateTime(Map<String, dynamic> json, String key) {
  final value = json[key];
  final parsed = value is String ? DateTime.tryParse(value) : null;
  if (parsed != null) return parsed.toLocal();
  throw FormatException('Expected "$key" to be an ISO 8601 date, got $value');
}

/// Writes a date in UTC, so the stored value does not depend on the device's
/// time zone.
String writeDateTime(DateTime value) => value.toUtc().toIso8601String();

/// Reads an enum stored by its [Enum.name].
T readEnum<T extends Enum>(
  Map<String, dynamic> json,
  String key,
  List<T> values,
) {
  final value = json[key];
  for (final candidate in values) {
    if (candidate.name == value) return candidate;
  }
  throw FormatException(
    'Expected "$key" to be one of ${values.map((v) => v.name)}, got $value',
  );
}
