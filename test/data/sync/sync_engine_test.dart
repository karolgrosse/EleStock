import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:elestock/data/database/app_database.dart';
import 'package:elestock/data/repositories/drift_inventory_repository.dart';
import 'package:elestock/data/services/remote_sync_service.dart';
import 'package:elestock/data/sync/sync_engine.dart';
import 'package:elestock/domain/models/item.dart';
import 'package:elestock/domain/models/stock_transaction.dart';
import 'package:flutter_test/flutter_test.dart';

/// An in-memory server. Like the trigger in `supabase/schema.sql`, it stamps
/// every written row with a `synced_at` from its own clock.
class _FakeServer implements RemoteSyncService {
  final tables = {
    for (final t in RemoteTable.values) t: <String, Map<String, dynamic>>{},
  };
  final upserted = <RemoteTable>[];
  bool offline = false;
  RemoteTable? rejects;
  var _clock = DateTime.utc(2026, 12, 1);

  /// [rejects] refuses writes only, like a row level security failure.
  void _check(RemoteTable table, {bool write = true}) {
    if (offline) throw const RemoteException('offline', offline: true);
    if (write && table == rejects) throw const RemoteException('rejected');
  }

  @override
  Future<void> upsert(
    RemoteTable table,
    List<Map<String, dynamic>> rows,
  ) async {
    _check(table);
    if (rows.isEmpty) return;
    upserted.add(table);
    for (final row in rows) {
      _clock = _clock.add(const Duration(seconds: 1));
      tables[table]![row['id'] as String] = {
        ...row,
        'synced_at': _clock.toIso8601String(),
      };
    }
  }

  @override
  Future<void> delete(RemoteTable table, String id) async {
    _check(table);
    tables[table]!.remove(id);
  }

  @override
  Future<List<Map<String, dynamic>>> fetchChangedSince(
    RemoteTable table,
    DateTime? since,
  ) async {
    _check(table, write: false);
    final rows =
        tables[table]!.values
            .where(
              (r) =>
                  since == null ||
                  DateTime.parse(r['synced_at'] as String).isAfter(since),
            )
            .toList()
          ..sort(
            (a, b) =>
                (a['synced_at'] as String).compareTo(b['synced_at'] as String),
          );
    return [
      for (final r in rows) {...r},
    ];
  }
}

/// One phone: its own database, repository and sync engine.
class _Phone {
  _Phone(_FakeServer server, {int maxAttempts = 5}) {
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftInventoryRepository(db, clock: () => _now);
    engine = SyncEngine(
      db,
      server,
      maxAttempts: maxAttempts,
      onItemChanged: changed.add,
      clock: () => _now,
    );
  }

  late final AppDatabase db;
  late final DriftInventoryRepository repo;
  late final SyncEngine engine;
  final changed = <Item>[];
  var _now = DateTime(2026, 12, 1, 10);

  /// Moves this phone's clock on, so later writes have a later updatedAt.
  void tick() => _now = _now.add(const Duration(minutes: 1));

  Future<int> outboxSize() async =>
      (await db.select(db.pendingChanges).get()).length;

  Future<Item> item(String id) async => (await repo.fetchItem(id))!;

  Future<void> take(String itemId, int quantity, String id) =>
      repo.recordTransaction(
        StockTransaction(
          id: id,
          itemId: itemId,
          memberName: 'Ola',
          type: TransactionType.take,
          quantity: quantity,
          timestamp: _now,
        ),
      );

  Future<void> close() => db.close();
}

const _resistors = Item(
  id: 'ignored',
  name: '10k resistor',
  category: ItemCategory.electronics,
  location: 'Shelf B / Box 3',
  quantity: 100,
  unit: 'pcs',
  lowStockThreshold: 20,
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late _FakeServer server;
  late _Phone phone;
  final others = <_Phone>[];

  _Phone anotherPhone() {
    final other = _Phone(server);
    others.add(other);
    return other;
  }

  setUp(() {
    server = _FakeServer();
    phone = _Phone(server);
  });

  tearDown(() async {
    await phone.close();
    for (final other in others) {
      await other.close();
    }
    others.clear();
  });

  group('push', () {
    test(
      'sends a new item with its opening stock and empties the outbox',
      () async {
        final item = await phone.repo.createItem(_resistors);

        final result = await phone.engine.push();

        expect(result.pushed, 1);
        expect(await phone.outboxSize(), 0);
        final row = server.tables[RemoteTable.items]![item.id]!;
        expect(row['name'], '10k resistor');
        expect(row['opening_stock'], 100);
        expect(row['updated_at'], isA<String>());
      },
    );

    test('sends items before the transactions that refer to them', () async {
      final item = await phone.repo.createItem(_resistors);
      await phone.take(item.id, 4, 't1');

      await phone.engine.push();

      expect(server.upserted, [RemoteTable.items, RemoteTable.transactions]);
      // The opening stock does not change when stock is taken.
      expect(server.tables[RemoteTable.items]![item.id]!['opening_stock'], 100);
      expect(server.tables[RemoteTable.items]![item.id]!['quantity'], 96);
    });

    test('sends a record changed several times offline once', () async {
      final item = await phone.repo.createItem(_resistors);
      await phone.repo.updateItem(item.copyWith(location: 'Shelf C'));
      await phone.repo.updateItem(item.copyWith(location: 'Shelf D'));

      final result = await phone.engine.push();

      expect(result.pushed, 1);
      expect(
        server.tables[RemoteTable.items]![item.id]!['location'],
        'Shelf D',
      );
    });

    test('keeps the outbox when offline', () async {
      await phone.repo.createItem(_resistors);
      server.offline = true;

      final result = await phone.engine.sync();

      expect(result.offline, isTrue);
      expect(await phone.outboxSize(), 1);
      final change =
          (await phone.db.select(phone.db.pendingChanges).get()).single;
      expect(change.attempts, 0, reason: 'offline is not a failed attempt');
    });

    test('sends the outbox once the network is back', () async {
      await phone.repo.createItem(_resistors);
      server.offline = true;
      await phone.engine.sync();

      server.offline = false;
      final result = await phone.engine.sync();

      expect(result.succeeded, isTrue);
      expect(await phone.outboxSize(), 0);
      expect(server.tables[RemoteTable.items], hasLength(1));
    });

    test('counts a rejected send and gives up after maxAttempts', () async {
      phone = _Phone(server, maxAttempts: 2);
      await phone.repo.createItem(_resistors);
      server.rejects = RemoteTable.items;

      final first = await phone.engine.push();
      await phone.engine.push();
      server.rejects = null;
      final third = await phone.engine.push();

      expect(first.error, 'rejected');
      expect(third.pushed, 0, reason: 'no longer retried');
      expect(await phone.outboxSize(), 1, reason: 'kept, not lost');
    });
  });

  group('pull', () {
    test(
      'a new item gets its stock from the opening stock and history',
      () async {
        final item = await phone.repo.createItem(_resistors);
        await phone.take(item.id, 4, 't1');
        await phone.engine.sync();

        final other = anotherPhone();
        final result = await other.engine.sync();

        expect(result.pulled, 2);
        expect((await other.item(item.id)).quantity, 96);
        expect(
          await other.repo.fetchTransactions(itemId: item.id),
          hasLength(1),
        );
      },
    );

    test('two phones that took stock offline agree afterwards', () async {
      final item = await phone.repo.createItem(_resistors);
      await phone.engine.sync();
      final other = anotherPhone();
      await other.engine.sync();

      // Both offline: each takes some, without seeing the other.
      await phone.take(item.id, 4, 't-phone');
      await other.take(item.id, 10, 't-other');

      await phone.engine.sync();
      await other.engine.sync();
      await phone.engine.sync();

      expect((await phone.item(item.id)).quantity, 86);
      expect((await other.item(item.id)).quantity, 86);
    });

    test(
      'newer details from the server win, but the stock stays local',
      () async {
        final item = await phone.repo.createItem(_resistors);
        await phone.engine.sync();
        final other = anotherPhone();
        await other.engine.sync();

        other.tick();
        await other.repo.updateItem(
          (await other.item(item.id)).copyWith(location: 'Drawer 7'),
        );
        await other.engine.sync();
        await phone.engine.sync();

        final updated = await phone.item(item.id);
        expect(updated.location, 'Drawer 7');
        expect(updated.quantity, 100);
        expect(phone.changed.map((i) => i.location), contains('Drawer 7'));
      },
    );

    test('a change not sent yet is not overwritten by the server', () async {
      final item = await phone.repo.createItem(_resistors);
      await phone.engine.sync();
      final other = anotherPhone();
      await other.engine.sync();
      other.tick();
      await other.repo.updateItem(
        (await other.item(item.id)).copyWith(location: 'Drawer 7'),
      );
      await other.engine.sync();

      // This phone edits too, but the server rejects its items for now.
      await phone.repo.updateItem(item.copyWith(location: 'Shelf A'));
      server.rejects = RemoteTable.items;
      await phone.engine.sync();

      expect((await phone.item(item.id)).location, 'Shelf A');
    });

    test('pulling everything again changes nothing', () async {
      final item = await phone.repo.createItem(_resistors);
      await phone.take(item.id, 4, 't1');
      await phone.engine.sync();
      final other = anotherPhone();
      await other.engine.sync();

      // A restarted app has no cursor and reads every row again.
      final restarted = SyncEngine(other.db, server);
      final result = await restarted.sync();

      expect(result.pulled, 0);
      expect((await other.item(item.id)).quantity, 96);
    });

    test('skips a bad row from the server and keeps the rest', () async {
      final item = await phone.repo.createItem(_resistors);
      await phone.engine.sync();
      server.tables[RemoteTable.items]!['broken'] = {
        'id': 'broken',
        'synced_at': DateTime.utc(2026, 12, 2).toIso8601String(),
      };

      final other = anotherPhone();
      final result = await other.engine.sync();

      expect(result.succeeded, isTrue);
      expect(await other.repo.fetchItems(), [await other.item(item.id)]);
    });
  });
}
