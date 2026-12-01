import 'dart:async';
import 'dart:convert';

import 'package:elestock/data/services/remote_sync_service.dart';
import 'package:elestock/data/services/supabase_sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A Supabase client whose HTTP requests go to [handler] instead of a server.
SupabaseClient _client(MockClientHandler handler) => SupabaseClient(
  'https://test.supabase.co',
  'test-publishable-key',
  httpClient: MockClient(handler),
  authOptions: const AuthClientOptions(autoRefreshToken: false),
);

/// What the fake server answers. PostgREST reads the response's request, so
/// [service] attaches it.
typedef _Reply = FutureOr<http.Response> Function(http.Request request);

_Reply _json(Object body, {int status = 200}) =>
    (request) => http.Response(
      jsonEncode(body),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );

_Reply _empty(int status) =>
    (request) => http.Response('', status, request: request);

void main() {
  late List<http.Request> requests;
  late SupabaseClient client;

  SupabaseSyncService service(_Reply reply) {
    client = _client((request) async {
      requests.add(request);
      return reply(request);
    });
    return SupabaseSyncService(client, timeout: const Duration(seconds: 1));
  }

  setUp(() => requests = []);
  tearDown(() => client.dispose());

  group('upsert', () {
    test('posts the rows to the table and merges on id', () async {
      final rows = [
        {'id': 'i1', 'name': 'M3 screw', 'quantity': 120},
      ];

      await service(_empty(201)).upsert(RemoteTable.items, rows);

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, '/rest/v1/items');
      expect(request.url.queryParameters['on_conflict'], 'id');
      expect(request.headers['Prefer'], contains('merge-duplicates'));
      expect(jsonDecode(request.body), rows);
    });

    test('sends nothing for an empty list', () async {
      await service(_empty(201)).upsert(RemoteTable.items, []);

      expect(requests, isEmpty);
    });
  });

  test('delete filters on the id', () async {
    await service(_empty(204)).delete(RemoteTable.orders, 'o1');

    final request = requests.single;
    expect(request.method, 'DELETE');
    expect(request.url.path, '/rest/v1/orders');
    expect(request.url.queryParameters['id'], 'eq.o1');
  });

  group('fetchChangedSince', () {
    test(
      'returns every row, in the order stored, when since is null',
      () async {
        final rows = [
          {'id': 't1'},
          {'id': 't2'},
        ];

        final result = await service(_json(rows))
            .fetchChangedSince(RemoteTable.transactions, null);

        expect(result, rows);
        final url = requests.single.url;
        expect(url.path, '/rest/v1/transactions');
        expect(url.queryParameters.containsKey('synced_at'), isFalse);
        expect(url.queryParameters['order'], 'synced_at.asc.nullslast');
      },
    );

    test('asks only for rows the server stored after since, in UTC', () async {
      await service(
        _json([]),
      ).fetchChangedSince(RemoteTable.items, DateTime.utc(2026, 12, 1, 9, 30));

      expect(
        requests.single.url.queryParameters['synced_at'],
        'gt.2026-12-01T09:30:00.000Z',
      );
    });
  });

  group('errors', () {
    test('a server error becomes a RemoteException that is not offline', () {
      final request =
          service(
            _json({
              'message': 'new row violates row-level security policy',
              'code': '42501',
            }, status: 403),
          ).upsert(RemoteTable.items, [
            {'id': 'i1'},
          ]);

      expect(
        request,
        throwsA(
          isA<RemoteException>()
              .having((e) => e.offline, 'offline', isFalse)
              .having((e) => e.message, 'message', contains('row-level')),
        ),
      );
    });

    test('no network becomes an offline RemoteException', () {
      final request = service(
        (_) => throw http.ClientException('Connection refused'),
      ).fetchChangedSince(RemoteTable.items, null);

      expect(
        request,
        throwsA(
          isA<RemoteException>().having((e) => e.offline, 'offline', isTrue),
        ),
      );
    });

    test(
      'a request that takes too long becomes an offline RemoteException',
      () {
        final request = service((request) async {
          await Future<void>.delayed(const Duration(seconds: 5));
          return _json([])(request);
        }).fetchChangedSince(RemoteTable.items, null);

        expect(
          request,
          throwsA(
            isA<RemoteException>().having((e) => e.offline, 'offline', isTrue),
          ),
        );
      },
    );
  });
}
