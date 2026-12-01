import 'json_fields.dart';

/// A logged-in team member. Transactions are recorded under their name.
class Member {
  const Member({
    required this.id,
    required this.email,
    required this.displayName,
  });

  final String id;
  final String email;

  /// Shown in the history and on the profile, e.g. "Ola Nowak".
  final String displayName;

  /// Parses one row of the `members` table. Throws a [FormatException] when a
  /// field is missing or has the wrong type.
  factory Member.fromJson(Map<String, dynamic> json) => Member(
    id: readString(json, 'id'),
    email: readString(json, 'email'),
    displayName: readString(json, 'display_name'),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'display_name': displayName,
  };

  Member copyWith({String? id, String? email, String? displayName}) => Member(
    id: id ?? this.id,
    email: email ?? this.email,
    displayName: displayName ?? this.displayName,
  );

  @override
  bool operator ==(Object other) =>
      other is Member &&
      other.id == id &&
      other.email == email &&
      other.displayName == displayName;

  @override
  int get hashCode => Object.hash(id, email, displayName);
}
