import 'package:elestock/domain/models/stock_transaction.dart';
import 'package:elestock/domain/stock.dart';
import 'package:flutter_test/flutter_test.dart';

StockTransaction _tx(
  String itemId,
  TransactionType type,
  int quantity, {
  int day = 1,
}) => StockTransaction(
  id: '$itemId-$type-$quantity-$day',
  itemId: itemId,
  memberName: 'A',
  type: type,
  quantity: quantity,
  timestamp: DateTime(2026, 11, day),
);

void main() {
  group('stockLevel', () {
    test('is the opening stock plus every delta', () {
      final history = [
        _tx('x', TransactionType.restock, 20),
        _tx('x', TransactionType.take, 4),
        _tx('x', TransactionType.putBack, 1),
        _tx('x', TransactionType.adjust, -2),
      ];

      expect(stockLevel(history), 15);
      expect(stockLevel(history, opening: 5), 20);
    });

    test('does not depend on the order of the transactions', () {
      final a = _tx('x', TransactionType.restock, 10, day: 1);
      final b = _tx('x', TransactionType.take, 3, day: 2);
      final c = _tx('x', TransactionType.take, 2, day: 3);

      expect(stockLevel([a, b, c]), stockLevel([c, a, b]));
    });

    test('is the opening stock when there are no transactions', () {
      expect(stockLevel(const [], opening: 7), 7);
    });
  });

  test('stockByItem keeps items apart and keeps items without history', () {
    final stock = stockByItem(
      [
        _tx('a', TransactionType.take, 4),
        _tx('b', TransactionType.restock, 10),
        _tx('a', TransactionType.take, 1),
      ],
      opening: {'a': 6, 'c': 3},
    );

    expect(stock, {'a': 1, 'b': 10, 'c': 3});
  });

  test('openingFor makes the history end at the current stock', () {
    final history = [
      _tx('x', TransactionType.take, 4),
      _tx('x', TransactionType.take, 10),
    ];

    final opening = openingFor(6, history);

    expect(opening, 20);
    expect(stockLevel(history, opening: opening), 6);
  });

  group('countCorrection', () {
    test('is negative when fewer are counted', () {
      expect(countCorrection(expected: 10, counted: 7), -3);
    });

    test('is zero when the count matches', () {
      expect(countCorrection(expected: 4, counted: 4), 0);
    });

    test('rejects a negative count', () {
      expect(
        () => countCorrection(expected: 4, counted: -1),
        throwsArgumentError,
      );
    });
  });
}
