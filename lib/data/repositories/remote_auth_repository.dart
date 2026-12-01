import '../../domain/models/member.dart';
import '../services/auth_service.dart';
import 'auth_repository.dart';

/// [AuthRepository] on top of an [AuthService] (Supabase Auth in the app).
///
/// Turns server accounts into [Member]s and service errors into the app's
/// own: a wrong password becomes [InvalidCredentialsException], anything
/// else stays an [AuthServiceException], which the login screen reports as
/// a connection problem.
class RemoteAuthRepository implements AuthRepository {
  RemoteAuthRepository(this._service);

  final AuthService _service;

  @override
  Member? get currentMember => toMember(_service.currentAccount);

  @override
  Stream<Member?> get memberChanges =>
      _service.accountChanges.map(toMember).distinct();

  @override
  Future<Member> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final account = await _service.signIn(
        email: email.trim(),
        password: password,
      );
      return toMember(account)!;
    } on AuthServiceException catch (e) {
      if (e.failure == AuthFailure.invalidCredentials) {
        throw const InvalidCredentialsException();
      }
      rethrow;
    }
  }

  @override
  Future<void> signOut() => _service.signOut();

  /// The display name is the account's `name` (set in the Supabase
  /// dashboard), or the part of the email before the @.
  static Member? toMember(AuthAccount? account) {
    if (account == null) return null;
    final name = account.name?.trim() ?? '';
    return Member(
      id: account.id,
      email: account.email,
      displayName: name.isNotEmpty ? name : account.email.split('@').first,
    );
  }
}
