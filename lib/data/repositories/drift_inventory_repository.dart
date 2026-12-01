import 'dart:async';

import 'package:drift/drift.dart';

import '../../domain/models/item.dart';
import '../../domain/models/order_entry.dart';
import '../../domain/models/stock_transaction.dart';
import '../database/app_database.dart';
import '../database/ids.dart';
import 'item_repository.dart';
import 'order_repository.dart';
import 'transaction_repository.dart';

/// Items, transactions and orders stored in the local drift database, which
/// works without a network.
///
/// Every write also queues a [PendingChanges] row in the same database
/// transaction, so the sync can send it to the server later. Like the fake,
/// one class implements all three interfaces because a transaction changes
/// both the history and the item.
class DriftInventoryRepository
    implements ItemRepository, TransactionRepository, OrderRepository {
  DriftInventoryRepository(
    this._db, {
    DateTime Function()? clock,
    String Function()? newId,
  }) : _clock = clock ?? DateTime.now,
       _newId = newId ?? newUuid;

  final AppDatabase _db;
  final DateTime Function() _clock;
  final String Function() _newId;
  final _updates = StreamController<Item>.broadcast();

  // ---------------------------------------------------------------- items

  @override
  Future<List<Item>> fetchItems() async {
    final rows = await (_db.select(
      _db.items,
    )..orderBy([(t) => OrderingTerm(expression: t.name)])).get();
    return List.unmodifiable(rows.map(_toItem));
  }

  @override
  Future<Item?> fetchItem(String id) async {
    final row = await _itemRow(id);
    return row == null ? null : _toItem(row);
  }

  @override
  Stream<Item> get itemUpdates => _updates.stream;

  /// Emits [item] on [itemUpdates]. The sync calls this after it wrote a
  /// change from the server, so open screens show it without a reload.
  void announceItemUpdate(Item item) => _updates.add(item);

  @override
  Future<Item> createItem(Item item) async {
    final saved = item.copyWith(id: _newId());
    await _db.transaction(() async {
      await _db.into(_db.items).insert(_itemCompanion(saved));
      await _queue(SyncEntity.item, saved.id);
    });
    _updates.add(saved);
    return saved;
  }

  @override
  Future<Item> updateItem(Item item) async {
    final saved = await _db.transaction(() async {
      final stored = await _itemRow(item.id);
      if (stored == null) throw StateError('No item with id ${item.id}');
      // Stock only changes through transactions.
      final saved = item.copyWith(quantity: stored.quantity);
      await _db.update(_db.items).replace(_itemCompanion(saved));
      await _queue(SyncEntity.item, saved.id);
      return saved;
    });
    _updates.add(saved);
    return saved;
  }

  // --------------------------------------------------------- transactions

  @override
  Future<List<StockTransaction>> fetchTransactions({String? itemId}) async {
    final query = _db.select(_db.stockTransactions);
    if (itemId != null) query.where((t) => t.itemId.equals(itemId));
    final rows = await query.get();
    return List.unmodifiable(rows.map(_toTransaction));
  }

  @override
  Future<Item> recordTransaction(StockTransaction transaction) async {
    final updated = await _db.transaction(() => _apply(transaction));
    _updates.add(updated);
    return updated;
  }

  /// Applies [transaction] to its item's stock and records it. Must run
  /// inside a database transaction, so that a failure changes nothing.
  Future<Item> _apply(StockTransaction transaction) async {
    final row = await _itemRow(transaction.itemId);
    if (row == null) {
      throw StateError('No item with id ${transaction.itemId}');
    }
    final newQuantity = row.quantity + transaction.delta;
    if (newQuantity < 0) throw InsufficientStockException(row.quantity);

    final updated = _toItem(row).copyWith(quantity: newQuantity);
    await _db.update(_db.items).replace(_itemCompanion(updated));
    await _db
        .into(_db.stockTransactions)
        .insert(_transactionCompanion(transaction));
    await _queue(SyncEntity.transaction, transaction.id);
    await _queue(SyncEntity.item, updated.id);
    return updated;
  }

  // --------------------------------------------------------------- orders

  @override
  Future<List<OrderEntry>> fetchOrders() async {
    final rows = await _db.select(_db.orders).get();
    return List.unmodifiable(rows.map(_toOrder));
  }

  @override
  Future<OrderEntry> placeOrder({
    required String itemId,
    required int quantity,
    required String memberName,
  }) {
    return _db.transaction(() async {
      if (await _itemRow(itemId) == null) {
        throw StateError('No item with id $itemId');
      }
      final order = OrderEntry(
        id: _newId(),
        itemId: itemId,
        quantity: quantity,
        memberName: memberName,
        orderedAt: _clock(),
      );
      await _db.into(_db.orders).insert(_orderCompanion(order));
      await _queue(SyncEntity.order, order.id);
      return order;
    });
  }

  @override
  Future<Item> receiveOrder(
    String orderId, {
    required String memberName,
  }) async {
    final updated = await _db.transaction(() async {
      final row = await (_db.select(
        _db.orders,
      )..where((t) => t.id.equals(orderId))).getSingleOrNull();
      if (row == null) throw StateError('No order with id $orderId');
      final order = _toOrder(row);
      if (!order.isOpen) {
        throw StateError('Order $orderId was already received');
      }

      final updated = await _apply(
        StockTransaction(
          id: _newId(),
          itemId: order.itemId,
          memberName: memberName,
          type: TransactionType.restock,
          quantity: order.quantity,
          timestamp: _clock(),
          note: 'Order delivered',
        ),
      );
      await _db
          .update(_db.orders)
          .replace(
            _orderCompanion(order.copyWith(status: OrderStatus.received)),
          );
      await _queue(SyncEntity.order, order.id);
      return updated;
    });
    _updates.add(updated);
    return updated;
  }

  void dispose() => _updates.close();

  // -------------------------------------------------------------- helpers

  Future<ItemRow?> _itemRow(String id) =>
      (_db.select(_db.items)..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<void> _queue(SyncEntity entity, String id) => _db
      .into(_db.pendingChanges)
      .insert(
        PendingChangesCompanion.insert(
          entity: entity,
          entityId: id,
          operation: ChangeOperation.upsert,
          createdAt: _clock(),
        ),
      );

  ItemsCompanion _itemCompanion(Item item) => ItemsCompanion.insert(
    id: item.id,
    name: item.name,
    category: item.category,
    location: item.location,
    quantity: item.quantity,
    unit: item.unit,
    lowStockThreshold: item.lowStockThreshold,
    partNumber: Value(item.partNumber),
    notes: Value(item.notes),
    updatedAt: _clock(),
  );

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

  static StockTransactionsCompanion _transactionCompanion(StockTransaction t) =>
      StockTransactionsCompanion.insert(
        id: t.id,
        itemId: t.itemId,
        memberName: t.memberName,
        type: t.type,
        quantity: t.quantity,
        timestamp: t.timestamp,
        note: Value(t.note),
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

  static OrdersCompanion _orderCompanion(OrderEntry o) =>
      OrdersCompanion.insert(
        id: o.id,
        itemId: o.itemId,
        quantity: o.quantity,
        memberName: o.memberName,
        orderedAt: o.orderedAt,
        status: o.status,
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
