import 'package:drift/drift.dart';

import '../tables/kasa_tables.dart';
import 'connection/connection.dart';

export '../tables/kasa_tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Users,
    PocketGroups,
    Pockets,
    Categories,
    Transactions,
    PocketValuations,
    SyncState,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? openConnection());

  factory AppDatabase.inMemory() => AppDatabase(openInMemoryConnection());

  @override
  int get schemaVersion => 1;

  @override
  DriftDatabaseOptions get options => const DriftDatabaseOptions(
        storeDateTimeAsText: true,
      );

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          await m.createAll();
          await _ensureIndexes();
        },
        beforeOpen: (OpeningDetails details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await _ensureIndexes();
        },
      );

  Future<void> _ensureIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_pocket_groups_user_updated '
      'ON pocket_groups (user_id, updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_pockets_user_updated '
      'ON pockets (user_id, updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_pockets_group_id '
      'ON pockets (group_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_categories_user_updated '
      'ON categories (user_id, updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_transactions_user_updated '
      'ON transactions (user_id, updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_transactions_user_occurred '
      'ON transactions (user_id, occurred_at DESC)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_transactions_pocket_id '
      'ON transactions (pocket_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_transactions_transfer_group_id '
      'ON transactions (transfer_group_id) '
      'WHERE transfer_group_id IS NOT NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_pocket_valuations_user_updated '
      'ON pocket_valuations (user_id, updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_pocket_valuations_pocket_date '
      'ON pocket_valuations (pocket_id, recorded_date DESC)',
    );
  }
}
