import 'package:drift/drift.dart';
import 'package:kasa_app/core/cycle.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/repositories/category_repository.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';
import 'package:kasa_app/data/repositories/transaction_repository.dart';

/// Core KPI cashflow summary computed strictly in integer minor units.
class CashflowKpi {
  const CashflowKpi({
    required this.totalIncomeMinor,
    required this.totalExpenseMinor,
    required this.netCashflowMinor,
  });

  final int totalIncomeMinor;
  final int totalExpenseMinor;
  final int netCashflowMinor;
}

/// Income vs. expense totals for a single cycle window.
class CashflowTrendPoint {
  const CashflowTrendPoint({
    required this.periodStart,
    required this.periodEnd,
    required this.incomeMinor,
    required this.expenseMinor,
  });

  final DateTime periodStart;
  final DateTime periodEnd;
  final int incomeMinor;
  final int expenseMinor;
}

/// Ranked category spending or income aggregate for donut + bar charts.
class CategoryBreakdownItem {
  const CategoryBreakdownItem({
    required this.categoryId,
    required this.name,
    this.colorHex,
    this.icon,
    required this.totalMinor,
  });

  final String categoryId;
  final String name;
  final String? colorHex;
  final String? icon;
  final int totalMinor;
}

/// Local-first analytics repository computing KPIs, cycle trends, and category
/// breakdowns directly from Drift SQLite.
///
/// Strictly excludes `transfer_in` and `transfer_out` from every aggregate.
class AnalyticsRepository {
  AnalyticsRepository(this._db);

  final AppDatabase _db;

  /// Watches cashflow KPIs (`income`, `expense`, `net`) for [userId].
  ///
  /// Transfers (`transfer_in`, `transfer_out`) and soft-deleted rows are strictly
  /// excluded. Expense totals are reported as positive integer magnitudes so
  /// `netCashflowMinor == totalIncomeMinor - totalExpenseMinor`.
  Stream<CashflowKpi> watchKpis(
    String userId, {
    DateRange? dateRange,
  }) {
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.transactions},
        )
        .watch()
        .asyncMap((_) => _loadKpis(userId, dateRange));
  }

  /// Watches [periodCount] cycle buckets of income vs. expense, oldest to newest.
  ///
  /// Transfers (`transfer_in`, `transfer_out`) and soft-deleted rows are strictly
  /// excluded.
  Stream<List<CashflowTrendPoint>> watchCashflowTrend(
    String userId, {
    required int cycleStartDay,
    required int periodCount,
    DateTime? referenceUtc,
  }) {
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.transactions},
        )
        .watch()
        .asyncMap(
          (_) => _loadCashflowTrend(
            userId,
            cycleStartDay: cycleStartDay,
            periodCount: periodCount,
            referenceUtc: referenceUtc,
          ),
        );
  }

  /// Watches ranked category totals for [kind] (`'income'` or `'expense'`).
  ///
  /// Sorted descending by `totalMinor` (then `name ASC`). Strictly excludes
  /// transfers (`transfer_in`, `transfer_out`) and soft-deleted rows.
  Stream<List<CategoryBreakdownItem>> watchCategoryBreakdown(
    String userId, {
    required String kind,
    DateRange? dateRange,
  }) {
    if (!CategoryKinds.all.contains(kind)) {
      throw ValidationException('Unsupported breakdown kind: $kind');
    }

    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.transactions, _db.categories},
        )
        .watch()
        .asyncMap((_) => _loadCategoryBreakdown(userId, kind, dateRange));
  }

  Future<CashflowKpi> _loadKpis(String userId, DateRange? dateRange) async {
    final txs = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.userId.equals(userId) &
                t.deletedAt.isNull() &
                t.type.isIn(TransactionTypes.incomeExpense),
          ))
        .get();

    var totalIncome = 0;
    var totalExpense = 0;
    for (final tx in txs) {
      if (dateRange != null && !dateRange.contains(tx.occurredAt)) {
        continue;
      }
      if (tx.type == TransactionTypes.income) {
        totalIncome += tx.amountMinor.abs();
      } else if (tx.type == TransactionTypes.expense) {
        totalExpense += tx.amountMinor.abs();
      }
    }

    return CashflowKpi(
      totalIncomeMinor: totalIncome,
      totalExpenseMinor: totalExpense,
      netCashflowMinor: totalIncome - totalExpense,
    );
  }

  Future<List<CashflowTrendPoint>> _loadCashflowTrend(
    String userId, {
    required int cycleStartDay,
    required int periodCount,
    DateTime? referenceUtc,
  }) async {
    if (periodCount <= 0) {
      return const [];
    }

    final cycles = computeRecentCycles(
      referenceUtc: (referenceUtc ?? DateTime.now()).toUtc(),
      cycleStartDay: cycleStartDay,
      periodCount: periodCount,
    );
    if (cycles.isEmpty) {
      return const [];
    }

    final txs = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.userId.equals(userId) &
                t.deletedAt.isNull() &
                t.type.isIn(TransactionTypes.incomeExpense),
          ))
        .get();

    final incomeBuckets = List<int>.filled(cycles.length, 0);
    final expenseBuckets = List<int>.filled(cycles.length, 0);

    for (final tx in txs) {
      for (var i = 0; i < cycles.length; i++) {
        if (cycles[i].contains(tx.occurredAt)) {
          if (tx.type == TransactionTypes.income) {
            incomeBuckets[i] += tx.amountMinor.abs();
          } else if (tx.type == TransactionTypes.expense) {
            expenseBuckets[i] += tx.amountMinor.abs();
          }
          break;
        }
      }
    }

    return List<CashflowTrendPoint>.generate(
      cycles.length,
      (i) => CashflowTrendPoint(
        periodStart: cycles[i].start,
        periodEnd: cycles[i].end,
        incomeMinor: incomeBuckets[i],
        expenseMinor: expenseBuckets[i],
      ),
      growable: false,
    );
  }

  Future<List<CategoryBreakdownItem>> _loadCategoryBreakdown(
    String userId,
    String kind,
    DateRange? dateRange,
  ) async {
    final txs = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.userId.equals(userId) &
                t.deletedAt.isNull() &
                t.type.equals(kind) &
                t.categoryId.isNotNull(),
          ))
        .get();

    if (txs.isEmpty) {
      return const [];
    }

    final totalsByCategory = <String, int>{};
    for (final tx in txs) {
      if (dateRange != null && !dateRange.contains(tx.occurredAt)) {
        continue;
      }
      final catId = tx.categoryId;
      if (catId == null) {
        continue;
      }
      totalsByCategory[catId] =
          (totalsByCategory[catId] ?? 0) + tx.amountMinor.abs();
    }

    if (totalsByCategory.isEmpty) {
      return const [];
    }

    final categories = await (_db.select(_db.categories)
          ..where((t) => t.userId.equals(userId)))
        .get();
    final categoryById = {for (final c in categories) c.id: c};

    final items = totalsByCategory.entries.map((entry) {
      final category = categoryById[entry.key];
      return CategoryBreakdownItem(
        categoryId: entry.key,
        name: category?.name ?? 'Unknown',
        colorHex: category?.colorHex,
        icon: category?.icon,
        totalMinor: entry.value,
      );
    }).toList();

    items.sort((a, b) {
      final byTotal = b.totalMinor.compareTo(a.totalMinor);
      if (byTotal != 0) {
        return byTotal;
      }
      return a.name.compareTo(b.name);
    });

    return items;
  }
}
