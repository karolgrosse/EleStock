import 'package:elestock/domain/item_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a label code reads back to the same id', () {
    for (final id in ['dt-crimp-16', 'bms-slave', 'item-12']) {
      expect(itemIdFromCode(itemCodeFor(id)), id);
    }
  });

  test('the label code is an elestock link', () {
    expect(itemCodeFor('tps'), 'elestock://items/tps');
  });

  test('accepts a plain id and a web link to an item', () {
    expect(itemIdFromCode(' tps '), 'tps');
    expect(itemIdFromCode('https://elestock.app/items/m6-bolt'), 'm6-bolt');
  });

  test('rejects empty text, other links and sentences', () {
    expect(itemIdFromCode(''), isNull);
    expect(itemIdFromCode('https://example.com/menu'), isNull);
    expect(itemIdFromCode('Table 4, free wifi'), isNull);
  });
}
