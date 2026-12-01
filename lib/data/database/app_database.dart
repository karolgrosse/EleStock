import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../domain/models/item.dart';
import '../../domain/models/order_entry.dart';
import '../../domain/models/stock_transaction.dart';

part 'app_database.g.dart';

// The local database is the source of truth the screens read. Changes are
// written here first and queued in [PendingChanges]; the sync service sends
// them to Supabase when there is a network.
//
// After changing a table, run:
//   dart run build_runner build
// and commit the regenerated app_database.g.dart (CI does not generate it).

@DataClassName('ItemRow')
class Items extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get category => textEnum<ItemCategory>()();
  TextColumn get location => text()();
  IntColumn get quantity => integer()();
  TextColumn get unit => text()();
  IntColumn get lowStockThreshold => integer()();
  TextColumn get partNumber => text().nullable()();
  TextColumn get notes => text().nullable()();

  /// When this row last changed on this device. The sync uses it to decide
  /// which side wins a conflict.
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('TransactionRow')
class StockTransactions extends Table {
  TextColumn get id => text()();
  TextColumn get itemId => text().references(Items, #id)();
  TextColumn get memberName => text()();
  TextColumn get type => textEnum<TransactionType>()();
  IntColumn get quantity => integer()();
  DateTimeColumn get timestamp => dateTime()();
  TextColumn get note => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('OrderRow')
class Orders extends Table {
  TextColumn get id => text()();
  TextColumn get itemId => text().references(Items, #id)();
  IntColumn get quantity => integer()();
  TextColumn get memberName => text()();
  DateTimeColumn get orderedAt => dateTime()();
  TextColumn get status => textEnum<OrderStatus>()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Which table a [PendingChanges] row points to.
enum SyncEntity { item, transaction, order }

/// What has to happen to the row on the server.
enum ChangeOperation { upsert, delete }

/// The outbox: every local change that the server has not seen yet, oldest
/// first. The row itself is read from its table when it is sent, so a row
/// changed twice offline is sent once with its latest values.
class PendingChanges extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get entity => textEnum<SyncEntity>()();
  TextColumn get entityId => text()();
  TextColumn get operation => textEnum<ChangeOperation>()();
  DateTimeColumn get createdAt => dateTime()();

  /// Failed send attempts, so the sync can back off or give up.
  IntColumn get attempts => integer().withDefault(const Constant(0))();
}

@DriftDatabase(tables: [Items, StockTransactions, Orders, PendingChanges])
class AppDatabase extends _$AppDatabase {
  /// Tests pass `NativeDatabase.memory()`.
  AppDatabase(super.executor);

  /// The database file on the device (IndexedDB/OPFS on the web).
  AppDatabase.open()
    : super(
        driftDatabase(
          name: 'elestock',
          web: DriftWebOptions(
            sqlite3Wasm: Uri.parse('sqlite3.wasm'),
            driftWorker: Uri.parse('drift_worker.js'),
          ),
        ),
      );

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
