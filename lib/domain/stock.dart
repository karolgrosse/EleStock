import 'models/stock_transaction.dart';

/// Stock is not a number that is overwritten: it follows from the history.
///
/// `stock = opening + sum of every transaction's delta`
///
/// [opening] is the stock before the first recorded transaction (for items
/// that existed before the app). New items start at 0 and get an
/// "initial stock" transaction instead, so their whole stock is explained by
/// the history. The order of [transactions] does not matter, which is what
/// makes offline sync safe: two devices that saw the same transactions in a
/// different order agree on the stock.
int stockLevel(Iterable<StockTransaction> transactions, {int opening = 0}) =>
    transactions.fold(opening, (stock, t) => stock + t.delta);

/// The stock of every item that appears in [transactions], plus every item
/// in [opening] (whose stock is its opening value if it has no transactions).
Map<String, int> stockByItem(
  Iterable<StockTransaction> transactions, {
  Map<String, int> opening = const {},
}) {
  final stock = {...opening};
  for (final t in transactions) {
    stock[t.itemId] = (stock[t.itemId] ?? 0) + t.delta;
  }
  return stock;
}

/// The opening stock that makes [transactions] end at [current]. Used once,
/// for data that only stored a current number.
int openingFor(int current, Iterable<StockTransaction> transactions) =>
    current - stockLevel(transactions);

/// The signed correction a stock count records: counting 7 when the app says
/// 10 records -3. Zero means the count matched.
int countCorrection({required int expected, required int counted}) {
  if (counted < 0) {
    throw ArgumentError.value(counted, 'counted', 'cannot be negative');
  }
  return counted - expected;
}
