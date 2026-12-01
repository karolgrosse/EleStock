import 'dart:async';

import 'package:elestock/data/repositories/auth_repository.dart';
import 'package:elestock/data/repositories/remote_auth_repository.dart';
import 'package:elestock/data/services/auth_service.dart';
import 'package:elestock/domain/models/member.dart';
import 'package:flutter_test/flutter_test.dart';

/// An [AuthService] that answers from memory, or fails with [failure].
class _FakeAuthService implements AuthService {
  AuthAccount? account;
  AuthFailure? failure;
  final changes = StreamController<AuthAccount?>.broadcast();

  @override
  AuthAccount? get currentAccount => account;

  @override
  Stream<AuthAccount?> get accountChanges => changes.stream;

  @override
  Future<AuthAccount> signIn({
    required String email,
    required String password,
  }) async {
    if (failure case final f?) throw AuthServiceException(f);
    return account = AuthAccount(id: 'u1', email: email, name: 'Ola Nowak');
  }

  @override
  Future<void> signOut() async {
    if (failure case final f?) throw AuthServiceException(f);
    account = null;
  }
}

void main() {
  test('turns the signed-in account into a member', () async {
    final repo = RemoteAuthRepository(_FakeAuthService());

    final member = await repo.signIn(email: ' ola@team.pl ', password: 'x');

    expect(
      member,
      const Member(id: 'u1', email: 'ola@team.pl', displayName: 'Ola Nowak'),
    );
  });

  test('uses the start of the email when the account has no name', () {
    final member = RemoteAuthRepository.toMember(
      const AuthAccount(id: 'u2', email: 'maksym@team.pl', name: '  '),
    );

    expect(member?.displayName, 'maksym');
  });

  test('a wrong password becomes InvalidCredentialsException', () {
    final service = _FakeAuthService()
      ..failure = AuthFailure.invalidCredentials;
    final repo = RemoteAuthRepository(service);

    expect(
      repo.signIn(email: 'ola@team.pl', password: 'nope'),
      throwsA(isA<InvalidCredentialsException>()),
    );
  });

  test('a connection problem is passed on, not called a wrong password', () {
    final service = _FakeAuthService()..failure = AuthFailure.offline;
    final repo = RemoteAuthRepository(service);

    expect(
      repo.signIn(email: 'ola@team.pl', password: 'secret'),
      throwsA(
        isA<AuthServiceException>().having(
          (e) => e.failure,
          'failure',
          AuthFailure.offline,
        ),
      ),
    );
  });

  test('reports sign-in and sign-out once each', () async {
    final service = _FakeAuthService();
    final repo = RemoteAuthRepository(service);
    final seen = <String?>[];
    final sub = repo.memberChanges.listen((m) => seen.add(m?.displayName));

    const ola = AuthAccount(id: 'u1', email: 'ola@team.pl', name: 'Ola');
    service.changes
      ..add(ola)
      ..add(ola) // e.g. a token refresh: same member, no new event
      ..add(null);
    await pumpEventQueue();

    expect(seen, ['Ola', null]);
    await sub.cancel();
  });
}
