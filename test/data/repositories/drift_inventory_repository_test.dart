import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:elestock/data/database/app_database.dart';
import 'package:elestock/data/repositories/drift_inventory_repository.dart';
import 'package:elestock/data/repositories/transaction_repository.dart';
import 'package:elestock/domain/models/item.dart';
import 'package:elestock/domain/models/order_entry.dart';
import 'package:elestock/domain/models/stock_transaction.dart';
import 'package:flutter_test/flutter_test.dart';

const _crimps = Item(
  id: 'ignored',
  name: 'Crimp contacts',
  category: ItemCategory.connectors,
  location: 'Shelf A / Box 1',
  quantity: 10,
  unit: 'pcs',
  lowStockThreshold: 5,
  partNumber: '0462-201',
);

final _now = DateTime.utc(2026, 12, 1, 10, 30, 15, 123);

StockTransaction _take(String itemId, int quantity, {String id = 't1'}) =>
    StockTransaction(
      id: id,
      itemId: itemId,
      memberName: 'Ola',
      type: TransactionType.take,
      quantity: quantity,
      timestamp: _now,
    );

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late AppDatabase db;
  late DriftInventoryRepository repo;
  var nextId = 0;

  setUp(() {
    nextId = 0;
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftInventoryRepository(
      db,
      clock: () => _now,
      newId: () => 'id-${++nextId}',
    );
  });

  tearDown(() async {
    repo.dispose();
    await db.close();
  });

  Future<List<PendingChange>> pending() => db.select(db.pendingChanges).get();

  group('items', () {
    test('createItem gives the item a new id, stores and emits it', () async {
      final emitted = expectLater(
        repo.itemUpdates,
        emits(_crimps.copyWith(id: 'id-1')),
      );

      final saved = await repo.createItem(_crimps);

      expect(saved, _crimps.copyWith(id: 'id-1'));
      expect(await repo.fetchItem('id-1'), saved);
      await emitted;
    });

    test('createItem queues the item for the server', () async {
      await repo.createItem(_crimps);

      final changes = await pending();
      expect(changes, hasLength(1));
      expect(changes.single.entity, SyncEntity.item);
      expect(changes.single.entityId, 'id-1');
      expect(changes.single.operation, ChangeOperation.upsert);
    });

    test('fetchItems returns items sorted by name', () async {
      await repo.createItem(_crimps.copyWith(name: 'Zip ties'));
      await repo.createItem(_crimps.copyWith(name: 'Bolts'));

      final names = (await repo.fetchItems()).map((i) => i.name);
      expect(names, ['Bolts', 'Zip ties']);
    });

    test('fetchItem returns null for an unknown id', () async {
      expect(await repo.fetchItem('nope'), isNull);
    });

    test('updateItem changes the details but keeps the stock', () async {
      final saved = await repo.createItem(_crimps);

      final updated = await repo.updateItem(
        saved.copyWith(location: 'Shelf B', quantity: 999, notes: 'Moved'),
      );

      expect(updated.location, 'Shelf B');
      expect(updated.notes, 'Moved');
      expect(updated.quantity, 10);
      expect(await repo.fetchItem(saved.id), updated);
    });

    test('updateItem throws a StateError for an unknown item', () async {
      expect(() => repo.updateItem(_crimps), throwsStateError);
    });
  });

  group('transactions', () {
    test('recordTransaction changes the stock and adds to history', () async {
      final item = await repo.createItem(_crimps);

      final updated = await repo.recordTransaction(_take(item.id, 4));

      expect(updated.quantity, 6);
      expect((await repo.fetchItem(item.id))!.quantity, 6);
      expect(await repo.fetchTransactions(itemId: item.id), [
        _take(item.id, 4),
      ]);
    });

    test('taking more than is left throws and changes nothing', () async {
      final item = await repo.createItem(_crimps);
      final changesBefore = (await pending()).length;

      await expectLater(
        repo.recordTransaction(_take(item.id, 11)),
        throwsA(
          isA<InsufficientStockException>().having(
            (e) => e.available,
            'available',
            10,
          ),
        ),
      );

      expect((await repo.fetchItem(item.id))!.quantity, 10);
      expect(await repo.fetchTransactions(), isEmpty);
      expect(await pending(), hasLength(changesBefore));
    });

    test('fetchTransactions filters by item', () async {
      final a = await repo.createItem(_crimps);
      final b = await repo.createItem(_crimps.copyWith(name: 'Bolts'));
      await repo.recordTransaction(_take(a.id, 1, id: 't1'));
      await repo.recordTransaction(_take(b.id, 1, id: 't2'));

      final forB = await repo.fetchTransactions(itemId: b.id);
      expect(forB.map((t) => t.id), ['t2']);
      expect(await repo.fetchTransactions(), hasLength(2));
    });
  });

  group('orders', () {
    test('receiveOrder restocks the item and marks the order', () async {
      final item = await repo.createItem(_crimps);
      final order = await repo.placeOrder(
        itemId: item.id,
        quantity: 20,
        memberName: 'Ola',
      );

      final updated = await repo.receiveOrder(order.id, memberName: 'Jan');

      expect(updated.quantity, 30);
      final orders = await repo.fetchOrders();
      expect(orders.single.status, OrderStatus.received);
      final restock = (await repo.fetchTransactions()).single;
      expect(restock.type, TransactionType.restock);
      expect(restock.memberName, 'Jan');
    });

    test('receiving an order twice throws a StateError', () async {
      final item = await repo.createItem(_crimps);
      final order = await repo.placeOrder(
        itemId: item.id,
        quantity: 5,
        memberName: 'Ola',
      );
      await repo.receiveOrder(order.id, memberName: 'Ola');

      expect(
        () => repo.receiveOrder(order.id, memberName: 'Ola'),
        throwsStateError,
      );
    });

    test('placeOrder throws a StateError for an unknown item', () async {
      expect(
        () => repo.placeOrder(itemId: 'nope', quantity: 1, memberName: 'Ola'),
        throwsStateError,
      );
    });
  });

  test('data is still there after the app restarts', () async {
    final dir = await Directory.systemTemp.createTemp('elestock_test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/db.sqlite');

    final first = AppDatabase(NativeDatabase(file));
    final firstRepo = DriftInventoryRepository(first, clock: () => _now);
    final item = await firstRepo.createItem(_crimps);
    await firstRepo.recordTransaction(_take(item.id, 3));
    firstRepo.dispose();
    await first.close();

    final second = AppDatabase(NativeDatabase(file));
    addTearDown(second.close);
    final secondRepo = DriftInventoryRepository(second);

    expect((await secondRepo.fetchItem(item.id))!.quantity, 7);
    expect(await secondRepo.fetchTransactions(), [_take(item.id, 3)]);
  });
}
