import 'package:drift/drift.dart';
import 'package:kasa_app/core/cycle.dart';
import 'package:kasa_app/core/ids.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';
import 'package:kasa_app/data/repositories/pocket_repository.dart';

/// Supported transaction types matching `transactions.type` in PostgreSQL.
abstract final class TransactionTypes {
  static const String income = 'income';
  static const String expense = 'expense';
  static const String transferIn = 'transfer_in';
  static const String transferOut = 'transfer_out';

  static const Set<String> incomeExpense = {income, expense};
  static const Set<String> transfers = {transferIn, transferOut};
  static const Set<String> all = {income, expense, transferIn, transferOut};
}

/// Filter parameters for local ledger queries.
class TransactionFilter {
  const TransactionFilter({
    this.searchQuery,
    this.pocketId,
    this.type,
    this.dateRange,
  });

  final String? searchQuery;
  final String? pocketId;
  final String? type;
  final DateRange? dateRange;
}

/// Enriched transaction row ready for zero-loading ledger rendering.
class TransactionListItem {
  const TransactionListItem({
    required this.transaction,
    required this.pocketName,
    required this.currencyCode,
    this.category,
    this.counterpartyPocketId,
    this.counterpartyPocketName,
  });

  final TransactionRecord transaction;
  final String pocketName;
  final String currencyCode;
  final CategoryRecord? category;
  final String? counterpartyPocketId;
  final String? counterpartyPocketName;

  bool get isTransfer => TransactionTypes.transfers.contains(transaction.type);
}

/// Paired transfer legs sharing a single `transferGroupId`.
class TransferPair {
  const TransferPair({
    required this.outgoing,
    required this.incoming,
  });

  final TransactionRecord outgoing;
  final TransactionRecord incoming;

  String get transferGroupId => outgoing.transferGroupId!;
}

/// Local-first Drift repository for income, expense, and atomic transfer entries.
class TransactionRepository {
  TransactionRepository(this._db);

  final AppDatabase _db;

  /// Watches non-deleted transactions matching [filter], newest `occurredAt` first.
  ///
  /// Performs instant local case-insensitive search on `note` and `category.name`.
  Stream<List<TransactionListItem>> watchTransactions(
    String userId, {
    TransactionFilter filter = const TransactionFilter(),
  }) {
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.transactions, _db.pockets, _db.categories},
        )
        .watch()
        .asyncMap((_) => _loadTransactions(userId, filter));
  }

  Future<List<TransactionListItem>> _loadTransactions(
    String userId,
    TransactionFilter filter,
  ) async {
    final allUserTxs = await (_db.select(_db.transactions)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.desc(t.occurredAt),
            (t) => OrderingTerm.desc(t.updatedAt),
            (t) => OrderingTerm.desc(t.id),
          ]))
        .get();

    if (allUserTxs.isEmpty) {
      return const [];
    }

    final pockets = await (_db.select(_db.pockets)
          ..where((t) => t.userId.equals(userId)))
        .get();
    final pocketById = {for (final p in pockets) p.id: p};

    final categories = await (_db.select(_db.categories)
          ..where((t) => t.userId.equals(userId)))
        .get();
    final categoryById = {for (final c in categories) c.id: c};

    // Index transfer legs across all non-deleted transactions so counterparty
    // names remain visible even when filtering to a single pocket.
    final transferLegsByGroup = <String, List<TransactionRecord>>{};
    for (final tx in allUserTxs) {
      final groupId = tx.transferGroupId;
      if (groupId != null) {
        transferLegsByGroup.putIfAbsent(groupId, () => []).add(tx);
      }
    }

    final normalizedQuery = filter.searchQuery?.trim().toLowerCase();
    final hasQuery = normalizedQuery != null && normalizedQuery.isNotEmpty;

    final results = <TransactionListItem>[];
    for (final tx in allUserTxs) {
      if (filter.pocketId != null && tx.pocketId != filter.pocketId) {
        continue;
      }
      if (filter.type != null && tx.type != filter.type) {
        continue;
      }
      if (filter.dateRange != null &&
          !filter.dateRange!.contains(tx.occurredAt)) {
        continue;
      }

      final category =
          tx.categoryId != null ? categoryById[tx.categoryId!] : null;

      if (hasQuery) {
        final noteMatch =
            tx.note?.toLowerCase().contains(normalizedQuery) ?? false;
        final categoryMatch =
            category?.name.toLowerCase().contains(normalizedQuery) ?? false;
        if (!noteMatch && !categoryMatch) {
          continue;
        }
      }

      final pocket = pocketById[tx.pocketId];
      String? counterpartyPocketId;
      String? counterpartyPocketName;
      final groupId = tx.transferGroupId;
      if (groupId != null) {
        final legs = transferLegsByGroup[groupId] ?? const [];
        for (final leg in legs) {
          if (leg.id != tx.id) {
            counterpartyPocketId = leg.pocketId;
            counterpartyPocketName = pocketById[leg.pocketId]?.name;
            break;
          }
        }
      }

      results.add(
        TransactionListItem(
          transaction: tx,
          pocketName: pocket?.name ?? '',
          currencyCode: pocket?.currencyCode ?? 'IDR',
          category: category,
          counterpartyPocketId: counterpartyPocketId,
          counterpartyPocketName: counterpartyPocketName,
        ),
      );
    }

    return results;
  }

  /// Creates an income (`+amountMinor`) or expense (`-amountMinor`) entry locally.
  ///
  /// Requires a non-null [categoryId], enforces positive [amountMinor] magnitude,
  /// marks `isDirty = true`, and rejects mutations on read-only Pluang pockets.
  Future<TransactionRecord> createIncomeOrExpense({
    required String userId,
    required String pocketId,
    required String type,
    required int amountMinor,
    required String? categoryId,
    String? note,
    DateTime? occurredAt,
  }) async {
    if (!TransactionTypes.incomeExpense.contains(type)) {
      throw ValidationException(
        'Transaction type must be "income" or "expense", got "$type".',
      );
    }
    if (amountMinor <= 0) {
      throw const ValidationException(
        'Transaction amount must be greater than zero.',
      );
    }
    if (categoryId == null || categoryId.trim().isEmpty) {
      throw const CategoryRequiredException();
    }

    final pocket = await _requireActivePocket(userId, pocketId);
    await _guardPocketWritable(userId, pocket);

    final category = await _requireActiveCategory(userId, categoryId);
    if (category.kind != type) {
      throw ValidationException(
        'Category "${category.name}" is kind "${category.kind}" and cannot be used for "$type".',
      );
    }

    final signedAmount =
        type == TransactionTypes.income ? amountMinor : -amountMinor;
    final now = DateTime.now().toUtc();
    final effectiveOccurredAt = (occurredAt ?? now).toUtc();
    final cleanedNote = _normalizeNote(note);
    final id = KasaIds.newId();

    await _db.into(_db.transactions).insert(
          TransactionsCompanion.insert(
            id: id,
            userId: userId,
            pocketId: pocket.id,
            type: type,
            amountMinor: signedAmount,
            categoryId: Value(category.id),
            transferGroupId: const Value.absent(),
            note: Value(cleanedNote),
            occurredAt: effectiveOccurredAt,
            updatedAt: now,
            deletedAt: const Value.absent(),
            isDirty: const Value(true),
          ),
        );

    return (_db.select(_db.transactions)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  /// Creates a pocket-to-pocket transfer atomically inside a single Drift transaction.
  ///
  /// Writes `transfer_out` (`-amountMinor`) on [fromPocketId] and `transfer_in`
  /// (`+amountMinor`) on [toPocketId] sharing the same `transferGroupId` with
  /// `categoryId = null`. Enforces the Pluang read-only guard on BOTH pockets.
  Future<TransferPair> createTransfer({
    required String userId,
    required String fromPocketId,
    required String toPocketId,
    required int amountMinor,
    String? note,
    DateTime? occurredAt,
  }) async {
    if (fromPocketId == toPocketId) {
      throw const TransferValidationException(
        'Source and destination pockets must be different.',
      );
    }
    if (amountMinor <= 0) {
      throw const TransferValidationException(
        'Transfer amount must be greater than zero.',
      );
    }

    return _db.transaction(() async {
      final fromPocket = await _requireActivePocket(userId, fromPocketId);
      final toPocket = await _requireActivePocket(userId, toPocketId);
      await _guardPocketWritable(userId, fromPocket);
      await _guardPocketWritable(userId, toPocket);

      final transferGroupId = KasaIds.newId();
      final outId = KasaIds.newId();
      final inId = KasaIds.newId();
      final now = DateTime.now().toUtc();
      final effectiveOccurredAt = (occurredAt ?? now).toUtc();
      final cleanedNote = _normalizeNote(note);

      await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              id: outId,
              userId: userId,
              pocketId: fromPocket.id,
              type: TransactionTypes.transferOut,
              amountMinor: -amountMinor,
              categoryId: const Value(null),
              transferGroupId: Value(transferGroupId),
              note: Value(cleanedNote),
              occurredAt: effectiveOccurredAt,
              updatedAt: now,
              deletedAt: const Value.absent(),
              isDirty: const Value(true),
            ),
          );

      await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              id: inId,
              userId: userId,
              pocketId: toPocket.id,
              type: TransactionTypes.transferIn,
              amountMinor: amountMinor,
              categoryId: const Value(null),
              transferGroupId: Value(transferGroupId),
              note: Value(cleanedNote),
              occurredAt: effectiveOccurredAt,
              updatedAt: now,
              deletedAt: const Value.absent(),
              isDirty: const Value(true),
            ),
          );

      final outgoing = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(outId)))
          .getSingle();
      final incoming = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(inId)))
          .getSingle();
      return TransferPair(outgoing: outgoing, incoming: incoming);
    });
  }

  /// Updates an existing income or expense transaction locally and marks it dirty.
  ///
  /// Throws [TransferValidationException] if called on a transfer leg; use
  /// [updateTransfer] instead so both legs stay in sync atomically.
  Future<TransactionRecord> updateTransaction({
    required String userId,
    required String transactionId,
    String? pocketId,
    String? type,
    int? amountMinor,
    String? categoryId,
    String? note,
    bool clearNote = false,
    DateTime? occurredAt,
  }) async {
    return _db.transaction(() async {
      final existing = await _requireActiveTransaction(userId, transactionId);
      if (TransactionTypes.transfers.contains(existing.type)) {
        throw const TransferValidationException(
          'Use updateTransfer to modify transfer transactions.',
        );
      }

      final targetType = type ?? existing.type;
      if (!TransactionTypes.incomeExpense.contains(targetType)) {
        throw ValidationException(
          'Transaction type must be "income" or "expense", got "$targetType".',
        );
      }

      final currentPocket =
          await _requireActivePocket(userId, existing.pocketId);
      await _guardPocketWritable(userId, currentPocket);

      final targetPocketId = pocketId ?? existing.pocketId;
      if (targetPocketId != existing.pocketId) {
        final targetPocket = await _requireActivePocket(userId, targetPocketId);
        await _guardPocketWritable(userId, targetPocket);
      }

      final targetCategoryId = categoryId ?? existing.categoryId;
      if (targetCategoryId == null || targetCategoryId.trim().isEmpty) {
        throw const CategoryRequiredException();
      }
      final category = await _requireActiveCategory(userId, targetCategoryId);
      if (category.kind != targetType) {
        throw ValidationException(
          'Category "${category.name}" is kind "${category.kind}" and cannot be used for "$targetType".',
        );
      }

      final int magnitude;
      if (amountMinor != null) {
        if (amountMinor <= 0) {
          throw const ValidationException(
            'Transaction amount must be greater than zero.',
          );
        }
        magnitude = amountMinor;
      } else {
        magnitude = existing.amountMinor.abs();
      }
      final signedAmount =
          targetType == TransactionTypes.income ? magnitude : -magnitude;

      final Value<String?> noteValue;
      if (clearNote) {
        noteValue = const Value(null);
      } else if (note != null) {
        noteValue = Value(_normalizeNote(note));
      } else {
        noteValue = const Value.absent();
      }

      final now = DateTime.now().toUtc();
      await (_db.update(_db.transactions)
            ..where((t) => t.id.equals(existing.id) & t.userId.equals(userId)))
          .write(
        TransactionsCompanion(
          pocketId: Value(targetPocketId),
          type: Value(targetType),
          amountMinor: Value(signedAmount),
          categoryId: Value(category.id),
          note: noteValue,
          occurredAt: occurredAt != null
              ? Value(occurredAt.toUtc())
              : const Value.absent(),
          updatedAt: Value(now),
          isDirty: const Value(true),
        ),
      );

      return (_db.select(_db.transactions)
            ..where((t) => t.id.equals(existing.id)))
          .getSingle();
    });
  }

  /// Atomically updates both legs of a transfer sharing [transferGroupId].
  Future<TransferPair> updateTransfer({
    required String userId,
    required String transferGroupId,
    String? fromPocketId,
    String? toPocketId,
    int? amountMinor,
    String? note,
    bool clearNote = false,
    DateTime? occurredAt,
  }) async {
    return _db.transaction(() async {
      final legs = await (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.userId.equals(userId) &
                  t.transferGroupId.equals(transferGroupId) &
                  t.deletedAt.isNull(),
            ))
          .get();

      TransactionRecord? outLeg;
      TransactionRecord? inLeg;
      for (final leg in legs) {
        if (leg.type == TransactionTypes.transferOut) {
          outLeg = leg;
        } else if (leg.type == TransactionTypes.transferIn) {
          inLeg = leg;
        }
      }

      if (outLeg == null || inLeg == null) {
        throw NotFoundException('Transfer group not found: $transferGroupId');
      }

      final currentFrom = await _requireActivePocket(userId, outLeg.pocketId);
      final currentTo = await _requireActivePocket(userId, inLeg.pocketId);
      await _guardPocketWritable(userId, currentFrom);
      await _guardPocketWritable(userId, currentTo);

      final targetFromId = fromPocketId ?? outLeg.pocketId;
      final targetToId = toPocketId ?? inLeg.pocketId;
      if (targetFromId == targetToId) {
        throw const TransferValidationException(
          'Source and destination pockets must be different.',
        );
      }

      if (targetFromId != outLeg.pocketId) {
        final targetFrom = await _requireActivePocket(userId, targetFromId);
        await _guardPocketWritable(userId, targetFrom);
      }
      if (targetToId != inLeg.pocketId) {
        final targetTo = await _requireActivePocket(userId, targetToId);
        await _guardPocketWritable(userId, targetTo);
      }

      final int targetAmount;
      if (amountMinor != null) {
        if (amountMinor <= 0) {
          throw const TransferValidationException(
            'Transfer amount must be greater than zero.',
          );
        }
        targetAmount = amountMinor;
      } else {
        targetAmount = inLeg.amountMinor.abs();
      }

      final Value<String?> noteValue;
      if (clearNote) {
        noteValue = const Value(null);
      } else if (note != null) {
        noteValue = Value(_normalizeNote(note));
      } else {
        noteValue = const Value.absent();
      }

      final now = DateTime.now().toUtc();
      final Value<DateTime> occurredValue =
          occurredAt != null ? Value(occurredAt.toUtc()) : const Value.absent();

      final outId = outLeg.id;
      final inId = inLeg.id;

      await (_db.update(_db.transactions)
            ..where((t) => t.id.equals(outId) & t.userId.equals(userId)))
          .write(
        TransactionsCompanion(
          pocketId: Value(targetFromId),
          amountMinor: Value(-targetAmount),
          note: noteValue,
          occurredAt: occurredValue,
          updatedAt: Value(now),
          isDirty: const Value(true),
        ),
      );

      await (_db.update(_db.transactions)
            ..where((t) => t.id.equals(inId) & t.userId.equals(userId)))
          .write(
        TransactionsCompanion(
          pocketId: Value(targetToId),
          amountMinor: Value(targetAmount),
          note: noteValue,
          occurredAt: occurredValue,
          updatedAt: Value(now),
          isDirty: const Value(true),
        ),
      );

      final updatedOut = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(outId)))
          .getSingle();
      final updatedIn = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(inId)))
          .getSingle();
      return TransferPair(outgoing: updatedOut, incoming: updatedIn);
    });
  }

  /// Soft-deletes a transaction locally and marks it dirty.
  ///
  /// When deleting either leg of a transfer, BOTH legs sharing the same
  /// `transferGroupId` are soft-deleted atomically.
  Future<void> softDeleteTransaction({
    required String userId,
    required String transactionId,
  }) async {
    await _db.transaction(() async {
      final existing = await _requireActiveTransaction(userId, transactionId);
      final now = DateTime.now().toUtc();
      final groupId = existing.transferGroupId;

      if (groupId != null) {
        final legs = await (_db.select(_db.transactions)
              ..where(
                (t) =>
                    t.userId.equals(userId) &
                    t.transferGroupId.equals(groupId) &
                    t.deletedAt.isNull(),
              ))
            .get();

        for (final leg in legs) {
          final pocket = await _requireActivePocket(userId, leg.pocketId);
          await _guardPocketWritable(userId, pocket);
        }

        await (_db.update(_db.transactions)
              ..where(
                (t) =>
                    t.userId.equals(userId) &
                    t.transferGroupId.equals(groupId) &
                    t.deletedAt.isNull(),
              ))
            .write(
          TransactionsCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
      } else {
        final pocket = await _requireActivePocket(userId, existing.pocketId);
        await _guardPocketWritable(userId, pocket);

        await (_db.update(_db.transactions)
              ..where(
                  (t) => t.id.equals(existing.id) & t.userId.equals(userId)))
            .write(
          TransactionsCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
      }
    });
  }

  String? _normalizeNote(String? note) {
    if (note == null) {
      return null;
    }
    final trimmed = note.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<TransactionRecord> _requireActiveTransaction(
    String userId,
    String transactionId,
  ) async {
    final tx = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.id.equals(transactionId) &
                t.userId.equals(userId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (tx == null) {
      throw NotFoundException('Transaction not found: $transactionId');
    }
    return tx;
  }

  Future<PocketRecord> _requireActivePocket(
    String userId,
    String pocketId,
  ) async {
    final pocket = await (_db.select(_db.pockets)
          ..where(
            (t) =>
                t.id.equals(pocketId) &
                t.userId.equals(userId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (pocket == null) {
      throw NotFoundException('Pocket not found: $pocketId');
    }
    return pocket;
  }

  Future<CategoryRecord> _requireActiveCategory(
    String userId,
    String categoryId,
  ) async {
    final category = await (_db.select(_db.categories)
          ..where(
            (t) =>
                t.id.equals(categoryId) &
                t.userId.equals(userId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (category == null) {
      throw NotFoundException('Category not found: $categoryId');
    }
    return category;
  }

  Future<void> _guardPocketWritable(String userId, PocketRecord pocket) async {
    if (pocket.pocketType != PocketTypes.investmentPluang) {
      return;
    }
    final user = await (_db.select(_db.users)
          ..where((t) => t.id.equals(userId)))
        .getSingleOrNull();
    if (user?.pluangEnabled ?? false) {
      throw const PluangReadOnlyException();
    }
  }
}
