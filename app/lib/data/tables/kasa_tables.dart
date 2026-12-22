import 'package:drift/drift.dart';

/// Mirrors PostgreSQL `users` table in `backend/migrations/0001_initial_schema.sql`.
///
/// Local-only column `isDirty` tracks unsynced mutations for offline-first push.
@DataClassName('UserRecord')
class Users extends Table {
  TextColumn get id => text()();
  TextColumn get googleSub => text().unique()();
  TextColumn get email => text()();
  TextColumn get displayName => text()();
  TextColumn get baseCurrency => text().withDefault(const Constant('IDR'))();
  IntColumn get cycleStartDay => integer().withDefault(const Constant(1))();
  BoolColumn get pluangEnabled =>
      boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
        'CHECK (cycle_start_day BETWEEN 1 AND 28)',
      ];
}

/// Mirrors PostgreSQL `pocket_groups` table in `backend/migrations/0001_initial_schema.sql`.
@DataClassName('PocketGroupRecord')
class PocketGroups extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {id, userId},
      ];

  @override
  List<String> get customConstraints => [
        'FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE',
      ];
}

/// Mirrors PostgreSQL `pockets` table in `backend/migrations/0001_initial_schema.sql`.
///
/// `initialBalanceMinor` stores integer minor units (whole Rupiah for IDR).
/// Never use `RealColumn` for monetary values.
@DataClassName('PocketRecord')
class Pockets extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get groupId => text()();
  TextColumn get name => text()();
  TextColumn get currencyCode => text().withDefault(const Constant('IDR'))();
  TextColumn get pocketType => text().withDefault(const Constant('standard'))();
  IntColumn get initialBalanceMinor =>
      integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {id, userId},
      ];

  @override
  List<String> get customConstraints => [
        "CHECK (pocket_type IN ('standard', 'investment_manual', 'investment_pluang'))",
        'FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE',
        'FOREIGN KEY (group_id, user_id) REFERENCES pocket_groups (id, user_id)',
      ];
}

/// Mirrors PostgreSQL `categories` table in `backend/migrations/0001_initial_schema.sql`.
///
/// Users always start with ZERO pre-seeded categories.
@DataClassName('CategoryRecord')
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get name => text()();
  TextColumn get kind => text()();
  TextColumn get icon => text().nullable()();
  TextColumn get colorHex => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
        {id, userId},
      ];

  @override
  List<String> get customConstraints => [
        "CHECK (kind IN ('income', 'expense'))",
        'FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE',
      ];
}

/// Mirrors PostgreSQL `transactions` table in `backend/migrations/0001_initial_schema.sql`.
///
/// `amountMinor` stores integer minor units (whole Rupiah for IDR).
/// Transfers are two linked rows sharing `transferGroupId`:
/// - `transfer_out`: `amountMinor < 0`, `categoryId == null`
/// - `transfer_in`: `amountMinor > 0`, `categoryId == null`
@DataClassName('TransactionRecord')
class Transactions extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get pocketId => text()();
  TextColumn get type => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get transferGroupId => text().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
        'FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE',
        'FOREIGN KEY (pocket_id, user_id) REFERENCES pockets (id, user_id)',
        'FOREIGN KEY (category_id, user_id) REFERENCES categories (id, user_id)',
        "CHECK (type IN ('income', 'expense', 'transfer_in', 'transfer_out'))",
        "CHECK ((type IN ('transfer_in', 'transfer_out') AND transfer_group_id IS NOT NULL AND category_id IS NULL) OR (type IN ('income', 'expense') AND transfer_group_id IS NULL))",
        "CHECK ((type = 'transfer_out' AND amount_minor < 0) OR (type = 'transfer_in' AND amount_minor > 0) OR (type IN ('income', 'expense')))",
      ];
}

/// Mirrors PostgreSQL `pocket_valuations` table in `backend/migrations/0001_initial_schema.sql`.
///
/// All valuation and FX columns are strictly `IntColumn` (`BIGINT` on server).
/// `recordedDate` is formatted as `YYYY-MM-DD`.
@DataClassName('PocketValuationRecord')
class PocketValuations extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get pocketId => text()();
  TextColumn get recordedDate => text()();
  IntColumn get marketValueMinor => integer()();
  IntColumn get usdValueCents => integer().nullable()();
  IntColumn get fxRateIdr => integer().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get isDirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
        'FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE',
        'FOREIGN KEY (pocket_id, user_id) REFERENCES pockets (id, user_id)',
      ];
}

/// Local-only key-value store for sync cursors and device-local preferences.
@DataClassName('SyncStateRecord')
class SyncState extends Table {
  TextColumn get key => text()();
  TextColumn get value => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}
