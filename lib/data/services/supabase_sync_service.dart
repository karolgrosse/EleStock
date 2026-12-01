import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'remote_sync_service.dart';

/// [RemoteSyncService] backed by Supabase (PostgREST).
///
/// This and the auth repository are the only places that talk to Supabase.
/// The client is passed in, so tests can give it a fake HTTP client.
class SupabaseSyncService implements RemoteSyncService {
  SupabaseSyncService(
    this._client, {
    this.timeout = const Duration(seconds: 10),
  });

  final SupabaseClient _client;

  /// How long one request may take before it counts as offline.
  final Duration timeout;

  @override
  Future<void> upsert(
    RemoteTable table,
    List<Map<String, dynamic>> rows,
  ) async {
    if (rows.isEmpty) return;
    await _guard(() => _client.from(table.name).upsert(rows, onConflict: 'id'));
  }

  @override
  Future<void> delete(RemoteTable table, String id) =>
      _guard(() => _client.from(table.name).delete().eq('id', id));

  @override
  Future<List<Map<String, dynamic>>> fetchChangedSince(
    RemoteTable table,
    DateTime? since,
  ) {
    var query = _client.from(table.name).select();
    if (since != null) {
      query = query.gt('updated_at', since.toUtc().toIso8601String());
    }
    return _guard(() => query.order('updated_at', ascending: true));
  }

  /// Runs [request] with a timeout and turns every failure into a
  /// [RemoteException], so callers never see Supabase or HTTP types.
  Future<T> _guard<T>(Future<T> Function() request) async {
    try {
      return await request().timeout(timeout);
    } on PostgrestException catch (e) {
      throw RemoteException(e.message);
    } on TimeoutException {
      throw const RemoteException('The server did not answer', offline: true);
    } on Exception catch (e) {
      // SocketException, http.ClientException, …: the server was not reached.
      throw RemoteException('No connection to the server: $e', offline: true);
    }
  }
}
