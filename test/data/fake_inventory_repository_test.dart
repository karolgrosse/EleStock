import 'package:elestock/data/repositories/fake_inventory_repository.dart';
import 'package:elestock/data/repositories/transaction_repository.dart';
import 'package:elestock/domain/models/item.dart';
import 'package:elestock/domain/models/stock_transaction.dart';
import 'package:elestock/domain/stock.dart';
import 'package:flutter_test/flutter_test.dart';

FakeInventoryRepository _repo() =>
    FakeInventoryRepository(delay: Duration.zero);

StockTransaction _take(String itemId, int quantity) => StockTransaction(
  id: 'take-$itemId-$quantity',
  itemId: itemId,
  memberName: 'Tester',
  type: TransactionType.take,
  quantity: quantity,
  timestamp: DateTime(2026, 12, 1),
);

const _newItem = Item(
  id: 'ignored',
  name: 'Ring terminal M5',
  category: ItemCategory.connectors,
  location: 'Shelf A / Box 9',
  quantity: 50,
  unit: 'pcs',
  lowStockThreshold: 10,
);

void main() {
  test('the seed items keep their seed quantity', () async {
    final item = await _repo().fetchItem('dt-crimp-16');

    expect(item!.quantity, 6);
  });

  test(
    'a recorded transaction changes the stock computed from history',
    () async {
      final repo = _repo();

      final updated = await repo.recordTransaction(_take('m6-bolt', 20));

      expect(updated.quantity, 100);
      expect((await repo.fetchItem('m6-bolt'))!.quantity, 100);
    },
  );

  test('refuses a transaction that would make the stock negative', () async {
    final repo = _repo();

    await expectLater(
      repo.recordTransaction(_take('tps', 3)),
      throwsA(isA<InsufficientStockException>()),
    );
    expect((await repo.fetchItem('tps'))!.quantity, 2);
    expect(await repo.fetchTransactions(itemId: 'tps'), hasLength(1));
  });

  test('a new item gets its starting quantity as a transaction', () async {
    final repo = _repo();

    final created = await repo.createItem(_newItem);
    final history = await repo.fetchTransactions(itemId: created.id);

    expect(created.quantity, 50);
    expect(history.single.type, TransactionType.restock);
    expect(history.single.note, 'Initial stock');
    expect(stockLevel(history), 50); // the history explains the whole stock
  });

  test('editing an item cannot change its stock', () async {
    final repo = _repo();
    final item = (await repo.fetchItem('heatshrink'))!;

    final saved = await repo.updateItem(
      item.copyWith(name: 'Heat shrink 3:1, 6 mm', quantity: 999),
    );

    expect(saved.name, 'Heat shrink 3:1, 6 mm');
    expect(saved.quantity, 8);
  });

  test('passes on a network failure instead of hiding it', () async {
    final repo = FakeInventoryRepository(delay: Duration.zero, failureRate: 1);

    await expectLater(
      repo.recordTransaction(_take('m6-bolt', 1)),
      throwsException,
    );
  });
}
