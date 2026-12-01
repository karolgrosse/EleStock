import 'dart:convert';

import 'package:elestock/data/services/auth_service.dart';
import 'package:elestock/data/services/supabase_auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase Auth whose HTTP requests go to [handler] instead of a server.
SupabaseAuthService _service(MockClientHandler handler) => SupabaseAuthService(
  GoTrueClient(
    url: 'https://test.supabase.co/auth/v1',
    headers: {'apikey': 'test-publishable-key'},
    httpClient: MockClient(handler),
    autoRefreshToken: false,
  ),
  timeout: const Duration(seconds: 1),
);

http.Response _json(Object body, int status) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// What Supabase Auth answers to a correct email and password.
Map<String, Object?> _session({String? name}) => {
  'access_token': 'token',
  'token_type': 'bearer',
  'expires_in': 3600,
  'expires_at': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
  'refresh_token': 'refresh',
  'user': {
    'id': 'u1',
    'aud': 'authenticated',
    'email': 'ola@team.pl',
    'app_metadata': <String, Object?>{},
    'user_metadata': {'name': ?name},
    'created_at': '2026-11-17T10:00:00Z',
  },
};

void main() {
  test('signs in with the password grant and returns the account', () async {
    late http.Request sent;
    final service = _service((request) async {
      sent = request;
      return _json(_session(name: 'Ola Nowak'), 200);
    });

    final account = await service.signIn(
      email: 'ola@team.pl',
      password: 'secret',
    );

    expect(sent.url.path, '/auth/v1/token');
    expect(sent.url.queryParameters['grant_type'], 'password');
    expect(jsonDecode(sent.body), containsPair('email', 'ola@team.pl'));
    expect(
      account,
      const AuthAccount(id: 'u1', email: 'ola@team.pl', name: 'Ola Nowak'),
    );
    expect(service.currentAccount, account);
  });

  test('a wrong password is reported as invalid credentials', () async {
    final service = _service(
      (_) async => _json({
        'code': 400,
        'error_code': 'invalid_credentials',
        'msg': 'Invalid login credentials',
      }, 400),
    );

    await expectLater(
      service.signIn(email: 'ola@team.pl', password: 'nope'),
      throwsA(
        isA<AuthServiceException>().having(
          (e) => e.failure,
          'failure',
          AuthFailure.invalidCredentials,
        ),
      ),
    );
  });

  test('no connection is reported as offline', () async {
    final service = _service(
      (_) async => throw http.ClientException('Connection refused'),
    );

    await expectLater(
      service.signIn(email: 'ola@team.pl', password: 'secret'),
      throwsA(
        isA<AuthServiceException>().having(
          (e) => e.failure,
          'failure',
          AuthFailure.offline,
        ),
      ),
    );
  });
}
