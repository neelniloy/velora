import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// Things created on the phone, waiting to reach the server
/// (docs/offline-sync.md, "The outbox pattern"). [id] is the record's own
/// UUID, generated once at creation and never regenerated: the server treats
/// a repeated ID as the same record, which is what prevents duplicates.
@DataClassName('OutboxEntry')
class Outbox extends Table {
  TextColumn get id => text()();

  /// `outlet` | `invoice` | `alert` | `alert_response`. Sent in that order.
  TextColumn get kind => text()();
  TextColumn get payload => text()(); // JSON body
  TextColumn get status =>
      text().withDefault(const Constant('pending'))(); // pending|sending|failed
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastErrorCode => text().nullable()();

  /// The friendly reason shown in "Needs attention" (schema 2).
  TextColumn get lastErrorMessage => text().nullable()();

  /// On `STOCK_INSUFFICIENT`: the products that are short, a JSON list of
  /// `ShortProduct` (schema 4).
  TextColumn get shortProducts => text().nullable()();

  /// Who created it (schema 2). Only that user's session sends it, so a
  /// second person signing in on this phone never sends someone else's work.
  TextColumn get userId => text().nullable()();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Location fixes waiting for `POST /tracking/pings` (field-tracking.md).
@DataClassName('PingEntry')
class PingBuffer extends Table {
  IntColumn get id => integer().autoIncrement()();
  RealColumn get lat => real()();
  RealColumn get lng => real()();
  RealColumn get accuracyM => real().nullable()();
  RealColumn get speed => real().nullable()();
  RealColumn get battery => real().nullable()();
  BoolColumn get isMocked => boolean().withDefault(const Constant(false))();
  DateTimeColumn get recordedAt => dateTime()();
}

/// Inactivity alerts raised on this phone and the SO's answers
/// (docs/api/tracking.md). Owned by the tracking service, which sends them
/// itself: `POST /tracking/alerts`, then `/so-response`. The phone's id makes
/// every resend the same alert (schema 3).
@DataClassName('TrackingAlertRow')
class TrackingAlerts extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get type => text().withDefault(const Constant('inactivity'))();
  DateTimeColumn get startedAt => dateTime()();
  RealColumn get lat => real().nullable()();
  RealColumn get lng => real().nullable()();

  /// The server has it (escalation runs from then).
  BoolColumn get raisedSent => boolean().withDefault(const Constant(false))();

  /// `working` | `acknowledged`; null while unanswered.
  TextColumn get response => text().nullable()();
  DateTimeColumn get respondedAt => dateTime().nullable()();
  BoolColumn get responseSent => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Small key/value state, e.g. the `serverTime` of the last delta sync per
/// table (offline-sync.md, "Delta sync").
class SyncMeta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Offline catalog (products.md "Offline catalog"). Prices are the server's
/// strings; the phone never recalculates them.
@DataClassName('CategoryRow')
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ProductRow')
class Products extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get brand => text().nullable()();
  TextColumn get sku => text().nullable()();
  TextColumn get unit => text()();
  TextColumn get categoryId => text()();
  TextColumn get categoryName => text()();
  TextColumn get mrp => text()();
  TextColumn get invoicePrice => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Outlets of the user's distributors, plus ones added on this phone and
/// not yet synced ([pendingSync]).
@DataClassName('OutletRow')
class Outlets extends Table {
  TextColumn get id => text()();
  TextColumn get distributorId => text()();
  TextColumn get name => text()();
  TextColumn get ownerName => text().nullable()();
  TextColumn get phone => text().nullable()();
  TextColumn get address => text().nullable()();
  TextColumn get areaName => text().nullable()();
  RealColumn get lat => real().nullable()();
  RealColumn get lng => real().nullable()();
  BoolColumn get pendingSync => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Invoices taken on this phone, for history before and after sync
/// (offline-sync.md "Showing state to the SO"). [linesJson] keeps names and
/// estimated prices for display; the outbox payload holds the request.
@DataClassName('LocalInvoiceRow')
class LocalInvoices extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get distributorId => text()();
  TextColumn get distributorName => text()();
  TextColumn get outletId => text()();
  TextColumn get outletName => text()();
  DateTimeColumn get clientCreatedAt => dateTime()();
  TextColumn get note => text().nullable()();
  TextColumn get linesJson => text()();
  IntColumn get itemCount => integer()();

  /// Estimated until synced, then the server's `total`.
  TextColumn get total => text()();

  /// pending | synced | failed
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  TextColumn get invoiceNo => text().nullable()();
  TextColumn get errorMessage => text().nullable()();

  /// Synced, but the distributor held too little (BR-12.4; schema 4).
  BoolColumn get stockShort => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// What each distributor held when last read (docs/api/stock.md), less the
/// orders this phone has sent since (schema 4). A distributor with no rows
/// was never read. Below 0 after a late order.
@DataClassName('StockRow')
class DistributorStock extends Table {
  TextColumn get distributorId => text()();
  TextColumn get productId => text()();
  IntColumn get qty => integer()();
  DateTimeColumn get readAt => dateTime()();

  @override
  Set<Column> get primaryKey => {distributorId, productId};
}

@DriftDatabase(
  tables: [
    Outbox,
    PingBuffer,
    SyncMeta,
    TrackingAlerts,
    Categories,
    Products,
    Outlets,
    LocalInvoices,
    DistributorStock,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? e, this._background = false])
    : super(e ?? driftDatabase(name: 'velora'));

  /// The tracking service's own connection to the same file. SQLite keeps
  /// the two consistent; this one must not touch the app's in-flight sends.
  AppDatabase.background() : this(null, true);

  final bool _background;

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(outbox, outbox.lastErrorMessage);
        await m.addColumn(outbox, outbox.userId);
        await m.createTable(categories);
        await m.createTable(products);
        await m.createTable(outlets);
        await m.createTable(localInvoices);
      }
      if (from < 3) await m.createTable(trackingAlerts);
      if (from < 4) {
        await m.addColumn(outbox, outbox.shortProducts);
        // Created above, with this column, when coming from schema 1.
        if (from >= 2) {
          await m.addColumn(localInvoices, localInvoices.stockShort);
        }
        await m.createTable(distributorStock);
      }
    },
    beforeOpen: (details) async {
      // Both connections write: wait for a lock rather than fail.
      await customStatement('PRAGMA busy_timeout = 5000');
      await customStatement('PRAGMA journal_mode = WAL');
      if (_background) return;
      // A crash mid-send leaves rows in `sending`: put them back. The
      // server's idempotency makes the resend safe.
      await (update(outbox)..where((o) => o.status.equals('sending'))).write(
        const OutboxCompanion(status: Value('pending')),
      );
    },
  );

  /// Live queries only notice this connection's writes; after another
  /// connection (background sync) wrote, tell them to re-read.
  void refreshLiveQueries() =>
      markTablesUpdated([outbox, localInvoices, outlets, distributorStock]);

  Future<String?> readMeta(String key) async => (await (select(
    syncMeta,
  )..where((m) => m.key.equals(key))).getSingleOrNull())?.value;

  Future<void> writeMeta(String key, String value) => into(
    syncMeta,
  ).insertOnConflictUpdate(SyncMetaCompanion.insert(key: key, value: value));

  Future<void> deleteMeta(String key) =>
      (delete(syncMeta)..where((m) => m.key.equals(key))).go();

  /// A different user signed in on this phone: drop the previous user's
  /// catalog, outlets, stock and sync markers. Outbox rows and local invoices stay
  /// (they carry their owner's id and only that user's session sends them).
  Future<void> clearReferenceData() => transaction(() async {
    await delete(categories).go();
    await delete(products).go();
    await delete(outlets).go();
    await delete(distributorStock).go();
    await delete(syncMeta).go();
  });

  /// Everything local goes with the session. Callers must make sure the
  /// outbox is empty (or the user accepted the loss) before calling this.
  Future<void> wipe() => transaction(() async {
    for (final t in allTables) {
      await delete(t).go();
    }
  });
}
