import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../../domain/models/item.dart';
import '../../domain/models/json_fields.dart';
import '../../domain/models/order_entry.dart';
import '../../domain/models/stock_transaction.dart';
import '../../domain/stock.dart';
import '../database/app_database.dart';
import '../services/remote_sync_service.dart';

/// What one sync run did.
@immutable
class SyncResult {
  const SyncResult({
    this.pushed = 0,
    this.pulled = 0,
    this.offline = false,
    this.error,
  });

  /// Local records sent to the server.
  final int pushed;

  /// Server records written to the local database.
  final int pulled;

  /// The server could not be reached; everything stays queued.
  final bool offline;

  /// The server rejected a request; the changes stay queued and count a
  /// failed attempt.
  final String? error;

  bool get succeeded => !offline && error == null;

  @override
  String toString() =>
      'SyncResult(pushed: $pushed, pulled: $pulled, offline: $offline'
      '${error == null ? '' : ', error: $error'})';
}

/// Keeps the local drift database and the server in step.
///
/// The local database is the source of truth the screens read, and every
/// local write queues a [PendingChanges] row (the outbox). [sync] first
/// pushes the outbox, then pulls what other phones changed.
///
/// Conflicts:
/// * Item details (name, location, …): the newer `updated_at` wins, and a
///   change still waiting in the outbox is never overwritten.
/// * Stock is never copied from the server. It follows from the history
///   (`domain/stock.dart`): each newly pulled transaction adds its delta. Two
///   phones that took parts offline therefore both end up with the right
///   stock once they have each other's transactions.
/// * Transactions never change, so they are only ever inserted.
class SyncEngine {
  SyncEngine(
    this._db,
    this._remote, {
    this.onItemChanged,
    this.maxAttempts = 5,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final RemoteSyncService _remote;

  /// Called after a pull changed an item, so the repository can emit it on
  /// `itemUpdates` and open screens update.
  final void Function(Item item)? onItemChanged;

  /// After this many rejected sends a change is no longer retried. It stays
  /// in the outbox so it is not lost.
  final int maxAttempts;
  final DateTime Function() _clock;

  /// The newest server `synced_at` seen per table. Kept in memory: after an
  /// app restart the first pull reads every row again, which is safe because
  /// applying a row twice changes nothing.
  final _cursors = <RemoteTable, DateTime>{};

  /// Items first, so the server has the item before its orders and
  /// transactions refer to it.
  static const _pushOrder = [
    SyncEntity.item,
    SyncEntity.order,
    SyncEntity.transaction,
  ];

  /// Fires when a local write adds a change to the outbox.
  Stream<void> get localChanges => _db
      .tableUpdates(
        TableUpdateQuery.onTable(
          _db.pendingChanges,
          limitUpdateKind: UpdateKind.insert,
        ),
      )
      .map((_) {});

  /// Pushes the outbox, then pulls. Does not pull while offline.
  Future<SyncResult> sync() async {
    final pushed = await push();
    if (pushed.offline) return pushed;
    final pulled = await pull();
    return SyncResult(
      pushed: pushed.pushed,
      pulled: pulled.pulled,
      offline: pulled.offline,
      error: pushed.error ?? pulled.error,
    );
  }

  // ----------------------------------------------------------------- push

  /// Sends every queued change, oldest first. A record changed several times
  /// offline is sent once, with its current values.
  Future<SyncResult> push() async {
    final changes =
        await (_db.select(_db.pendingChanges)
              ..where((c) => c.attempts.isSmallerThanValue(maxAttempts))
              ..orderBy([(c) => OrderingTerm(expression: c.id)]))
            .get();

    final byEntity = <SyncEntity, Map<String, List<PendingChange>>>{};
    for (final change in changes) {
      byEntity
          .putIfAbsent(change.entity, () => {})
          .putIfAbsent(change.entityId, () => [])
          .add(change);
    }

    var pushed = 0;
    for (final entity in _pushOrder) {
      final byId = byEntity[entity];
      if (byId == null) continue;
      final table = _tableOf(entity);

      final upserts = <Map<String, dynamic>>[];
      final deletes = <String>[];
      for (final MapEntry(key: id, value: queued) in byId.entries) {
        final row = queued.last.operation == ChangeOperation.delete
            ? null
            : await _localJson(entity, id);
        if (row == null) {
          deletes.add(id);
        } else {
          upserts.add(row);
        }
      }

      final sent = [for (final queued in byId.values) ...queued];
      try {
        await _remote.upsert(table, upserts);
        for (final id in deletes) {
          await _remote.delete(table, id);
        }
      } on RemoteException catch (e) {
        if (e.offline) return SyncResult(pushed: pushed, offline: true);
        debugPrint('Sync: the server rejected ${table.name}: ${e.message}');
        await _countFailedAttempt(sent);
        return SyncResult(pushed: pushed, error: e.message);
      }

      // Only the rows read above: a write made while sending queued a new
      // row, which the next run sends.
      await (_db.delete(
        _db.pendingChanges,
      )..where((c) => c.id.isIn(sent.map((c) => c.id)))).go();
      pushed += byId.length;
    }
    return SyncResult(pushed: pushed);
  }

  /// The server row for a local record, or null when it no longer exists.
  Future<Map<String, dynamic>?> _localJson(SyncEntity entity, String id) async {
    switch (entity) {
      case SyncEntity.item:
        final row = await _itemRow(id);
        if (row == null) return null;
        final history = await (_db.select(
          _db.stockTransactions,
        )..where((t) => t.itemId.equals(id))).get();
        return {
          ..._toItem(row).toJson(),
          'opening_stock':
              row.quantity - stockLevel(history.map(_toTransaction)),
          'updated_at': writeDateTime(row.updatedAt),
        };
      case SyncEntity.transaction:
        final row = await (_db.select(
          _db.stockTransactions,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
        if (row == null) return null;
        return {
          ..._toTransaction(row).toJson(),
          'updated_at': writeDateTime(row.timestamp),
        };
      case SyncEntity.order:
        final row = await _orderRow(id);
        if (row == null) return null;
        return {
          ..._toOrder(row).toJson(),
          'updated_at': writeDateTime(_clock()),
        };
    }
  }

  Future<void> _countFailedAttempt(List<PendingChange> changes) =>
      _db.transaction(() async {
        for (final change in changes) {
          await (_db.update(
            _db.pendingChanges,
          )..where((c) => c.id.equals(change.id))).write(
            PendingChangesCompanion(attempts: Value(change.attempts + 1)),
          );
        }
      });

  // ----------------------------------------------------------------- pull

  /// Writes what the server stored since the last pull into the local
  /// database, in one database transaction.
  Future<SyncResult> pull() async {
    final List<Map<String, dynamic>> items, orders, transactions;
    try {
      // Items first: anything an order or transaction refers to is then
      // already in this pull or in the local database.
      items = await _fetch(RemoteTable.items);
      orders = await _fetch(RemoteTable.orders);
      transactions = await _fetch(RemoteTable.transactions);
    } on RemoteException catch (e) {
      return SyncResult(
        offline: e.offline,
        error: e.offline ? null : e.message,
      );
    }

    final changedItems = <String>{};
    final cursors = <RemoteTable, DateTime>{};
    var pulled = 0;

    await _db.transaction(() async {
      final pending = await _pendingKeys();

      Future<void> apply(
        RemoteTable table,
        List<Map<String, dynamic>> rows,
        Future<_Pulled> Function(Map<String, dynamic> json) applyRow,
      ) async {
        var blocked = false;
        for (final json in rows) {
          final outcome = await applyRow(json);
          if (outcome == _Pulled.changed) pulled++;
          // A row that refers to an item this phone does not have yet is
          // fetched again next time: the cursor stops before it.
          if (outcome == _Pulled.blocked) blocked = true;
          if (!blocked) {
            final syncedAt = _syncedAt(json);
            if (syncedAt != null) cursors[table] = syncedAt;
          }
        }
      }

      await apply(RemoteTable.items, items, (json) async {
        final outcome = await _pullItem(json, pending);
        if (outcome == _Pulled.changed) changedItems.add(json['id'] as String);
        return outcome;
      });
      await apply(
        RemoteTable.orders,
        orders,
        (json) => _pullOrder(json, pending),
      );
      await apply(RemoteTable.transactions, transactions, (json) async {
        final outcome = await _pullTransaction(json);
        if (outcome == _Pulled.changed) {
          changedItems.add(json['item_id'] as String);
        }
        return outcome;
      });
    });

    _cursors.addAll(cursors);
    final callback = onItemChanged;
    if (callback != null) {
      for (final id in changedItems) {
        final row = await _itemRow(id);
        if (row != null) callback(_toItem(row));
      }
    }
    return SyncResult(pulled: pulled);
  }

  Future<List<Map<String, dynamic>>> _fetch(RemoteTable table) =>
      _remote.fetchChangedSince(table, _cursors[table]);

  Future<_Pulled> _pullItem(
    Map<String, dynamic> json,
    Set<String> pending,
  ) async {
    final Item remote;
    final DateTime remoteUpdatedAt;
    final int openingStock;
    try {
      remote = Item.fromJson(json);
      remoteUpdatedAt = readDateTime(json, 'updated_at');
      openingStock = readInt(json, 'opening_stock');
    } on FormatException catch (e) {
      debugPrint('Sync: skipped a bad item from the server: ${e.message}');
      return _Pulled.skipped;
    }

    final local = await _itemRow(remote.id);
    if (local == null) {
      // New to this phone: its pulled transactions add up to the stock.
      await _db
          .into(_db.items)
          .insert(
            ItemsCompanion.insert(
              id: remote.id,
              name: remote.name,
              category: remote.category,
              location: remote.location,
              quantity: openingStock,
              unit: remote.unit,
              lowStockThreshold: remote.lowStockThreshold,
              partNumber: Value(remote.partNumber),
              notes: Value(remote.notes),
              updatedAt: remoteUpdatedAt,
            ),
          );
      return _Pulled.changed;
    }

    if (pending.contains(_key(SyncEntity.item, remote.id)) ||
        !remoteUpdatedAt.isAfter(local.updatedAt)) {
      return _Pulled.unchanged;
    }
    // Details only: the local stock follows from the local history.
    await (_db.update(_db.items)..where((t) => t.id.equals(remote.id))).write(
      ItemsCompanion(
        name: Value(remote.name),
        category: Value(remote.category),
        location: Value(remote.location),
        unit: Value(remote.unit),
        lowStockThreshold: Value(remote.lowStockThreshold),
        partNumber: Value(remote.partNumber),
        notes: Value(remote.notes),
        updatedAt: Value(remoteUpdatedAt),
      ),
    );
    return _Pulled.changed;
  }

  Future<_Pulled> _pullOrder(
    Map<String, dynamic> json,
    Set<String> pending,
  ) async {
    final OrderEntry remote;
    try {
      remote = OrderEntry.fromJson(json);
    } on FormatException catch (e) {
      debugPrint('Sync: skipped a bad order from the server: ${e.message}');
      return _Pulled.skipped;
    }
    if (pending.contains(_key(SyncEntity.order, remote.id))) {
      return _Pulled.unchanged;
    }
    if (await _itemRow(remote.itemId) == null) return _Pulled.blocked;

    final local = await _orderRow(remote.id);
    if (local != null && _toOrder(local) == remote) return _Pulled.unchanged;
    await _db
        .into(_db.orders)
        .insertOnConflictUpdate(
          OrdersCompanion.insert(
            id: remote.id,
            itemId: remote.itemId,
            quantity: remote.quantity,
            memberName: remote.memberName,
            orderedAt: remote.orderedAt,
            status: remote.status,
          ),
        );
    return _Pulled.changed;
  }

  Future<_Pulled> _pullTransaction(Map<String, dynamic> json) async {
    final StockTransaction remote;
    try {
      remote = StockTransaction.fromJson(json);
    } on FormatException catch (e) {
      debugPrint(
        'Sync: skipped a bad transaction from the server: ${e.message}',
      );
      return _Pulled.skipped;
    }

    final known = await (_db.select(
      _db.stockTransactions,
    )..where((t) => t.id.equals(remote.id))).getSingleOrNull();
    if (known != null) return _Pulled.unchanged;

    final item = await _itemRow(remote.itemId);
    if (item == null) return _Pulled.blocked;

    await _db
        .into(_db.stockTransactions)
        .insert(
          StockTransactionsCompanion.insert(
            id: remote.id,
            itemId: remote.itemId,
            memberName: remote.memberName,
            type: remote.type,
            quantity: remote.quantity,
            timestamp: remote.timestamp,
            note: Value(remote.note),
          ),
        );
    // The stock changes, the details do not: updatedAt stays as it is.
    await (_db.update(_db.items)..where((t) => t.id.equals(item.id))).write(
      ItemsCompanion(quantity: Value(item.quantity + remote.delta)),
    );
    return _Pulled.changed;
  }

  /// Every record with a change this phone has not sent yet.
  Future<Set<String>> _pendingKeys() async {
    final changes = await _db.select(_db.pendingChanges).get();
    return {for (final c in changes) _key(c.entity, c.entityId)};
  }

  static String _key(SyncEntity entity, String id) => '${entity.name}:$id';

  static DateTime? _syncedAt(Map<String, dynamic> json) {
    try {
      return readDateTime(json, 'synced_at');
    } on FormatException {
      return null;
    }
  }

  // -------------------------------------------------------------- helpers

  static RemoteTable _tableOf(SyncEntity entity) => switch (entity) {
    SyncEntity.item => RemoteTable.items,
    SyncEntity.transaction => RemoteTable.transactions,
    SyncEntity.order => RemoteTable.orders,
  };

  Future<ItemRow?> _itemRow(String id) =>
      (_db.select(_db.items)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<OrderRow?> _orderRow(String id) =>
      (_db.select(_db.orders)..where((t) => t.id.equals(id))).getSingleOrNull();

  static Item _toItem(ItemRow row) => Item(
    id: row.id,
    name: row.name,
    category: row.category,
    location: row.location,
    quantity: row.quantity,
    unit: row.unit,
    lowStockThreshold: row.lowStockThreshold,
    partNumber: row.partNumber,
    notes: row.notes,
  );

  static StockTransaction _toTransaction(TransactionRow row) =>
      StockTransaction(
        id: row.id,
        itemId: row.itemId,
        memberName: row.memberName,
        type: row.type,
        quantity: row.quantity,
        timestamp: row.timestamp,
        note: row.note,
      );

  static OrderEntry _toOrder(OrderRow row) => OrderEntry(
    id: row.id,
    itemId: row.itemId,
    quantity: row.quantity,
    memberName: row.memberName,
    orderedAt: row.orderedAt,
    status: row.status,
  );
}

enum _Pulled {
  changed,
  unchanged,

  /// Bad data from the server; ignored for good.
  skipped,

  /// Refers to an item this phone does not have yet; retried next pull.
  blocked,
}
