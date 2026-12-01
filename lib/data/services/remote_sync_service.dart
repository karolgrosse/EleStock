/// The server tables the sync reads and writes. [Enum.name] is the table
/// name in `supabase/schema.sql`.
enum RemoteTable { items, transactions, orders }

/// A request to the server failed.
///
/// [offline] is true when the server could not be reached at all (no
/// network, timeout): the change should simply be sent again later. When it
/// is false the server answered with an error, e.g. a rejected row, and
/// retrying the same data may keep failing.
class RemoteException implements Exception {
  const RemoteException(this.message, {this.offline = false});

  final String message;
  final bool offline;

  @override
  String toString() => 'RemoteException($message, offline: $offline)';
}

/// Raw access to the server tables, for the sync.
///
/// Works with JSON maps (the models' `toJson` plus `updated_at`), not with
/// models: deciding what to send and what to keep is the sync's job.
abstract interface class RemoteSyncService {
  /// Inserts [rows] into [table], or replaces the rows with the same `id`.
  ///
  /// Throws [RemoteException] when the request fails.
  Future<void> upsert(RemoteTable table, List<Map<String, dynamic>> rows);

  /// Deletes the row with [id] from [table]. Deleting a row that does not
  /// exist is not an error.
  ///
  /// Throws [RemoteException] when the request fails.
  Future<void> delete(RemoteTable table, String id);

  /// Returns the rows of [table] that the server stored after [since], in
  /// the order it stored them, or every row when [since] is null.
  ///
  /// Uses the server-set `synced_at` column, so the device clock does not
  /// matter. Pass the largest `synced_at` you have seen as the next [since].
  ///
  /// Throws [RemoteException] when the request fails.
  Future<List<Map<String, dynamic>>> fetchChangedSince(
    RemoteTable table,
    DateTime? since,
  );
}
