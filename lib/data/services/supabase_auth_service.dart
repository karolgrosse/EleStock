import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';

/// [AuthService] backed by Supabase Auth (email and password).
///
/// The client is passed in, so tests can give it a fake HTTP client.
class SupabaseAuthService implements AuthService {
  SupabaseAuthService(this._auth, {this.timeout = const Duration(seconds: 10)});

  final GoTrueClient _auth;

  /// How long one request may take before it counts as offline.
  final Duration timeout;

  @override
  AuthAccount? get currentAccount => _toAccount(_auth.currentUser);

  @override
  Stream<AuthAccount?> get accountChanges =>
      _auth.onAuthStateChange.map((state) => _toAccount(state.session?.user));

  @override
  Future<AuthAccount> signIn({
    required String email,
    required String password,
  }) async {
    final response = await _guard(
      () => _auth.signInWithPassword(email: email, password: password),
    );
    final account = _toAccount(response.user);
    if (account == null) {
      throw const AuthServiceException(AuthFailure.invalidCredentials);
    }
    return account;
  }

  @override
  Future<void> signOut() => _guard(_auth.signOut);

  /// Runs [request] with a timeout and turns every failure into an
  /// [AuthServiceException].
  Future<T> _guard<T>(Future<T> Function() request) async {
    try {
      return await request().timeout(timeout);
    } on AuthRetryableFetchException catch (e) {
      throw AuthServiceException(AuthFailure.offline, e.message);
    } on AuthException catch (e) {
      final failure = e.code == 'invalid_credentials'
          ? AuthFailure.invalidCredentials
          : AuthFailure.other;
      throw AuthServiceException(failure, e.message);
    } on TimeoutException {
      throw const AuthServiceException(
        AuthFailure.offline,
        'The server did not answer',
      );
    } on Exception catch (e) {
      // SocketException, http.ClientException, …: the server was not reached.
      throw AuthServiceException(AuthFailure.offline, '$e');
    }
  }

  static AuthAccount? _toAccount(User? user) {
    if (user == null) return null;
    final name = user.userMetadata?['name'];
    return AuthAccount(
      id: user.id,
      email: user.email ?? '',
      name: name is String ? name : null,
    );
  }
}
