import 'package:elestock/domain/models/item.dart';
import 'package:elestock/domain/models/member.dart';
import 'package:elestock/domain/models/order_entry.dart';
import 'package:elestock/domain/models/stock_transaction.dart';
import 'package:flutter_test/flutter_test.dart';

const _item = Item(
  id: 'i1',
  name: 'M3 screw',
  category: ItemCategory.fasteners,
  location: 'Shelf A / Box 2',
  quantity: 120,
  unit: 'pcs',
  lowStockThreshold: 20,
  partNumber: 'DIN912-M3x10',
  notes: 'Stainless',
);

Map<String, dynamic> _itemJson() => {
  'id': 'i1',
  'name': 'M3 screw',
  'category': 'fasteners',
  'location': 'Shelf A / Box 2',
  'quantity': 120,
  'unit': 'pcs',
  'low_stock_threshold': 20,
  'part_number': 'DIN912-M3x10',
  'notes': 'Stainless',
};

void main() {
  group('Item JSON', () {
    test('round-trips through toJson and fromJson', () {
      expect(Item.fromJson(_item.toJson()), _item);
    });

    test('uses snake_case keys for the database columns', () {
      expect(_item.toJson(), _itemJson());
    });

    test('accepts missing optional fields', () {
      final json = _itemJson()
        ..remove('part_number')
        ..remove('notes');
      final item = Item.fromJson(json);
      expect(item.partNumber, isNull);
      expect(item.notes, isNull);
    });

    test('accepts a whole number sent as a double', () {
      final json = _itemJson()..['quantity'] = 120.0;
      expect(Item.fromJson(json).quantity, 120);
    });

    test('throws FormatException when a required field is missing', () {
      final json = _itemJson()..remove('name');
      expect(() => Item.fromJson(json), throwsFormatException);
    });

    test('throws FormatException for a fractional quantity', () {
      final json = _itemJson()..['quantity'] = 1.5;
      expect(() => Item.fromJson(json), throwsFormatException);
    });

    test('throws FormatException for an unknown category', () {
      final json = _itemJson()..['category'] = 'food';
      expect(() => Item.fromJson(json), throwsFormatException);
    });
  });

  group('StockTransaction JSON', () {
    final transaction = StockTransaction(
      id: 't1',
      itemId: 'i1',
      memberName: 'Ola Nowak',
      type: TransactionType.putBack,
      quantity: 4,
      timestamp: DateTime(2026, 12, 1, 10, 30),
      note: 'Leftovers',
    );

    test('round-trips through toJson and fromJson', () {
      expect(StockTransaction.fromJson(transaction.toJson()), transaction);
    });

    test('stores the timestamp in UTC', () {
      final stored = transaction.toJson()['created_at'] as String;
      expect(stored, endsWith('Z'));
    });

    test('reads a Postgres timestamptz with an offset', () {
      final json = transaction.toJson()
        ..['created_at'] = '2026-12-01T09:30:00+00:00';
      final parsed = StockTransaction.fromJson(json);
      expect(
        parsed.timestamp.isAtSameMomentAs(DateTime.utc(2026, 12, 1, 9, 30)),
        isTrue,
      );
    });

    test('throws FormatException for an invalid date', () {
      final json = transaction.toJson()..['created_at'] = 'yesterday';
      expect(() => StockTransaction.fromJson(json), throwsFormatException);
    });
  });

  group('OrderEntry JSON', () {
    final order = OrderEntry(
      id: 'o1',
      itemId: 'i1',
      quantity: 50,
      memberName: 'Ola Nowak',
      orderedAt: DateTime(2026, 11, 30, 18),
      status: OrderStatus.received,
    );

    test('round-trips through toJson and fromJson', () {
      expect(OrderEntry.fromJson(order.toJson()), order);
    });

    test('treats a missing status as ordered', () {
      final json = order.toJson()..remove('status');
      expect(OrderEntry.fromJson(json).status, OrderStatus.ordered);
    });

    test('throws FormatException when item_id is not a string', () {
      final json = order.toJson()..['item_id'] = 7;
      expect(() => OrderEntry.fromJson(json), throwsFormatException);
    });
  });

  group('Member JSON', () {
    const member = Member(
      id: 'm1',
      email: 'ola@example.com',
      displayName: 'Ola Nowak',
    );

    test('round-trips through toJson and fromJson', () {
      expect(Member.fromJson(member.toJson()), member);
    });

    test('throws FormatException when display_name is missing', () {
      final json = member.toJson()..remove('display_name');
      expect(() => Member.fromJson(json), throwsFormatException);
    });
  });
}
