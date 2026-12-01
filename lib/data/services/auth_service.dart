/// An account as the auth server describes it. The auth repository turns it
/// into a `Member`.
class AuthAccount {
  const AuthAccount({required this.id, required this.email, this.name});

  final String id;
  final String email;

  /// The `name` field of the account's metadata, if it has one.
  final String? name;

  @override
  bool operator ==(Object other) =>
      other is AuthAccount &&
      other.id == id &&
      other.email == email &&
      other.name == name;

  @override
  int get hashCode => Object.hash(id, email, name);
}

/// Why an [AuthService] call failed.
enum AuthFailure {
  /// The email or password is wrong.
  invalidCredentials,

  /// The server could not be reached (no network, timeout).
  offline,

  /// The server answered with another error.
  other,
}

/// An [AuthService] call failed. Callers never see SDK or HTTP types.
class AuthServiceException implements Exception {
  const AuthServiceException(this.failure, [this.message = '']);

  final AuthFailure failure;
  final String message;

  @override
  String toString() => 'AuthServiceException(${failure.name}, $message)';
}

/// Raw access to the auth server: sign in, sign out, and who is signed in.
///
/// The server keeps the session on the device and refreshes it.
abstract interface class AuthService {
  /// The signed-in account, or null. Available at once on app start when a
  /// session was saved on the device.
  AuthAccount? get currentAccount;

  /// Emits the account on every sign-in, sign-out or expired session.
  Stream<AuthAccount?> get accountChanges;

  /// Signs in with email and password and returns the account.
  ///
  /// Throws [AuthServiceException]: [AuthFailure.invalidCredentials] for a
  /// wrong email or password, [AuthFailure.offline] when the server cannot
  /// be reached.
  Future<AuthAccount> signIn({required String email, required String password});

  /// Signs out on this device.
  ///
  /// Throws [AuthServiceException] when the request fails.
  Future<void> signOut();
}
