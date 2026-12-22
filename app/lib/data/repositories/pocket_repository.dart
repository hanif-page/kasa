import 'package:drift/drift.dart';
import 'package:kasa_app/core/ids.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';

/// Supported pocket types matching `pockets.pocket_type` in PostgreSQL.
abstract final class PocketTypes {
  static const String standard = 'standard';
  static const String investmentManual = 'investment_manual';
  static const String investmentPluang = 'investment_pluang';

  static const Set<String> all = {
    standard,
    investmentManual,
    investmentPluang,
  };
}

/// A pocket paired with its computed integer minor-unit balance and latest valuation.
class PocketWithBalance {
  const PocketWithBalance({
    required this.pocket,
    required this.balanceMinor,
    this.latestValuation,
  });

  final PocketRecord pocket;
  final int balanceMinor;
  final PocketValuationRecord? latestValuation;
}

/// A pocket group paired with its active pockets and aggregated integer balance.
class PocketGroupWithPockets {
  const PocketGroupWithPockets({
    required this.group,
    required this.pockets,
    required this.totalMinor,
  });

  final PocketGroupRecord group;
  final List<PocketWithBalance> pockets;
  final int totalMinor;
}

/// Local-first Drift repository for pocket groups, pockets, and balances.
class PocketRepository {
  PocketRepository(this._db);

  final AppDatabase _db;

  /// Watches all non-deleted pocket groups and their pockets with computed balances.
  ///
  /// For `investment_pluang` pockets, uses the latest `PocketValuation.marketValueMinor`
  /// when present; otherwise falls back to `initialBalanceMinor + SUM(tx.amountMinor)`.
  Stream<List<PocketGroupWithPockets>> watchGroupedPockets(String userId) {
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {
            _db.pocketGroups,
            _db.pockets,
            _db.transactions,
            _db.pocketValuations,
          },
        )
        .watch()
        .asyncMap((_) => _loadGroupedPockets(userId));
  }

  /// Watches whether the user still needs the quick-start onboarding guide.
  ///
  /// Emits `true` when the user has zero non-deleted pockets OR zero non-deleted
  /// categories (since Kasa starts every user with zero pre-seeded categories).
  Stream<bool> watchNeedsOnboarding(String userId) {
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.pockets, _db.categories, _db.transactions},
        )
        .watch()
        .asyncMap((_) => _needsOnboarding(userId));
  }

  /// Fetches all non-deleted pocket groups and their pockets with computed balances.
  Future<List<PocketGroupWithPockets>> _loadGroupedPockets(
      String userId) async {
    final groups = await (_db.select(_db.pocketGroups)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.asc(t.sortOrder),
            (t) => OrderingTerm.asc(t.name),
          ]))
        .get();

    if (groups.isEmpty) {
      return const [];
    }

    final pockets = await (_db.select(_db.pockets)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();

    final txs = await (_db.select(_db.transactions)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull()))
        .get();

    final valuations = await (_db.select(_db.pocketValuations)
          ..where((t) => t.userId.equals(userId))
          ..orderBy([
            (t) => OrderingTerm.desc(t.recordedDate),
            (t) => OrderingTerm.desc(t.updatedAt),
          ]))
        .get();

    final txSumsByPocket = <String, int>{};
    for (final tx in txs) {
      txSumsByPocket[tx.pocketId] =
          (txSumsByPocket[tx.pocketId] ?? 0) + tx.amountMinor;
    }

    final latestValuationByPocket = <String, PocketValuationRecord>{};
    for (final val in valuations) {
      latestValuationByPocket.putIfAbsent(val.pocketId, () => val);
    }

    final pocketsByGroup = <String, List<PocketWithBalance>>{};
    for (final pocket in pockets) {
      final latestVal = latestValuationByPocket[pocket.id];
      final int balanceMinor;
      if (pocket.pocketType == PocketTypes.investmentPluang &&
          latestVal != null) {
        balanceMinor = latestVal.marketValueMinor;
      } else {
        balanceMinor =
            pocket.initialBalanceMinor + (txSumsByPocket[pocket.id] ?? 0);
      }

      pocketsByGroup.putIfAbsent(pocket.groupId, () => []).add(
            PocketWithBalance(
              pocket: pocket,
              balanceMinor: balanceMinor,
              latestValuation: latestVal,
            ),
          );
    }

    return groups.map((group) {
      final groupPockets = pocketsByGroup[group.id] ?? const [];
      var totalMinor = 0;
      for (final item in groupPockets) {
        totalMinor += item.balanceMinor;
      }
      return PocketGroupWithPockets(
        group: group,
        pockets: groupPockets,
        totalMinor: totalMinor,
      );
    }).toList(growable: false);
  }

  Future<bool> _needsOnboarding(String userId) async {
    final activePockets = await (_db.select(_db.pockets)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..limit(1))
        .get();
    if (activePockets.isEmpty) {
      return true;
    }

    final activeCategories = await (_db.select(_db.categories)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..limit(1))
        .get();
    if (activeCategories.isEmpty) {
      return true;
    }

    final activeTransactions = await (_db.select(_db.transactions)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..limit(1))
        .get();
    return activeTransactions.isEmpty;
  }

  /// Creates a new pocket group locally and marks it dirty for background sync.
  Future<PocketGroupRecord> createGroup({
    required String userId,
    required String name,
    int? sortOrder,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const ValidationException('Pocket group name cannot be empty.');
    }

    final now = DateTime.now().toUtc();
    final resolvedSortOrder = sortOrder ?? await _nextGroupSortOrder(userId);
    final id = KasaIds.newId();

    await _db.into(_db.pocketGroups).insert(
          PocketGroupsCompanion.insert(
            id: id,
            userId: userId,
            name: trimmedName,
            sortOrder: Value(resolvedSortOrder),
            updatedAt: now,
            deletedAt: const Value.absent(),
            isDirty: const Value(true),
          ),
        );

    return (_db.select(_db.pocketGroups)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  /// Renames an active pocket group and marks it dirty for background sync.
  Future<PocketGroupRecord> renameGroup({
    required String userId,
    required String groupId,
    required String name,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const ValidationException('Pocket group name cannot be empty.');
    }

    final existing = await _requireActiveGroup(userId, groupId);
    final now = DateTime.now().toUtc();

    await (_db.update(_db.pocketGroups)
          ..where((t) => t.id.equals(existing.id) & t.userId.equals(userId)))
        .write(
      PocketGroupsCompanion(
        name: Value(trimmedName),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );

    return (_db.select(_db.pocketGroups)
          ..where((t) => t.id.equals(existing.id)))
        .getSingle();
  }

  /// Reorders active pocket groups atomically according to [orderedGroupIds].
  Future<void> reorderGroups({
    required String userId,
    required List<String> orderedGroupIds,
  }) async {
    if (orderedGroupIds.isEmpty) {
      return;
    }

    await _db.transaction(() async {
      final now = DateTime.now().toUtc();
      for (var index = 0; index < orderedGroupIds.length; index++) {
        final groupId = orderedGroupIds[index];
        final existing = await _requireActiveGroup(userId, groupId);
        await (_db.update(_db.pocketGroups)
              ..where(
                  (t) => t.id.equals(existing.id) & t.userId.equals(userId)))
            .write(
          PocketGroupsCompanion(
            sortOrder: Value(index),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
      }
    });
  }

  /// Soft-deletes a pocket group and any non-deleted pockets inside it atomically.
  ///
  /// Throws [PluangReadOnlyException] if any active pocket in the group is a
  /// Pluang-synced pocket while Pluang sync is enabled for the user.
  Future<void> softDeleteGroup({
    required String userId,
    required String groupId,
  }) async {
    await _db.transaction(() async {
      final existing = await _requireActiveGroup(userId, groupId);
      final pluangEnabled = await _isPluangEnabled(userId);
      final groupPockets = await (_db.select(_db.pockets)
            ..where(
              (t) =>
                  t.userId.equals(userId) &
                  t.groupId.equals(existing.id) &
                  t.deletedAt.isNull(),
            ))
          .get();

      if (pluangEnabled) {
        for (final pocket in groupPockets) {
          if (pocket.pocketType == PocketTypes.investmentPluang) {
            throw const PluangReadOnlyException(
              'Cannot delete a group containing a read-only Pluang pocket while Pluang sync is enabled.',
            );
          }
        }
      }

      final now = DateTime.now().toUtc();
      if (groupPockets.isNotEmpty) {
        await (_db.update(_db.pockets)
              ..where(
                (t) =>
                    t.userId.equals(userId) &
                    t.groupId.equals(existing.id) &
                    t.deletedAt.isNull(),
              ))
            .write(
          PocketsCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
      }

      await (_db.update(_db.pocketGroups)
            ..where((t) => t.id.equals(existing.id) & t.userId.equals(userId)))
          .write(
        PocketGroupsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          isDirty: const Value(true),
        ),
      );
    });
  }

  /// Creates a new pocket locally and marks it dirty for background sync.
  Future<PocketRecord> createPocket({
    required String userId,
    required String groupId,
    required String name,
    String currencyCode = 'IDR',
    String pocketType = PocketTypes.standard,
    int initialBalanceMinor = 0,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const ValidationException('Pocket name cannot be empty.');
    }
    final normalizedCurrency = currencyCode.trim().toUpperCase();
    if (normalizedCurrency.isEmpty) {
      throw const ValidationException('Currency code cannot be empty.');
    }
    if (!PocketTypes.all.contains(pocketType)) {
      throw ValidationException('Unsupported pocket type: $pocketType');
    }

    await _requireActiveGroup(userId, groupId);
    if (pocketType == PocketTypes.investmentPluang &&
        await _isPluangEnabled(userId)) {
      throw const PluangReadOnlyException(
        'Cannot manually create a Pluang-synced pocket while Pluang sync is enabled.',
      );
    }

    final now = DateTime.now().toUtc();
    final id = KasaIds.newId();

    await _db.into(_db.pockets).insert(
          PocketsCompanion.insert(
            id: id,
            userId: userId,
            groupId: groupId,
            name: trimmedName,
            currencyCode: Value(normalizedCurrency),
            pocketType: Value(pocketType),
            initialBalanceMinor: Value(initialBalanceMinor),
            updatedAt: now,
            deletedAt: const Value.absent(),
            isDirty: const Value(true),
          ),
        );

    return (_db.select(_db.pockets)..where((t) => t.id.equals(id))).getSingle();
  }

  /// Updates an existing active pocket locally and marks it dirty.
  ///
  /// Throws [PluangReadOnlyException] when Pluang sync is enabled and either
  /// the existing pocket or the requested [pocketType] is `investment_pluang`.
  Future<PocketRecord> updatePocket({
    required String userId,
    required String pocketId,
    String? groupId,
    String? name,
    String? currencyCode,
    String? pocketType,
    int? initialBalanceMinor,
  }) async {
    final existing = await _requireActivePocket(userId, pocketId);
    final pluangEnabled = await _isPluangEnabled(userId);

    if (pluangEnabled && existing.pocketType == PocketTypes.investmentPluang) {
      throw const PluangReadOnlyException();
    }

    if (pocketType != null) {
      if (!PocketTypes.all.contains(pocketType)) {
        throw ValidationException('Unsupported pocket type: $pocketType');
      }
      if (pluangEnabled && pocketType == PocketTypes.investmentPluang) {
        throw const PluangReadOnlyException(
          'Cannot convert a pocket to Pluang-synced while Pluang sync is enabled.',
        );
      }
    }

    if (groupId != null) {
      await _requireActiveGroup(userId, groupId);
    }

    final String? trimmedName;
    if (name != null) {
      trimmedName = name.trim();
      if (trimmedName.isEmpty) {
        throw const ValidationException('Pocket name cannot be empty.');
      }
    } else {
      trimmedName = null;
    }

    final String? normalizedCurrency;
    if (currencyCode != null) {
      normalizedCurrency = currencyCode.trim().toUpperCase();
      if (normalizedCurrency.isEmpty) {
        throw const ValidationException('Currency code cannot be empty.');
      }
    } else {
      normalizedCurrency = null;
    }

    final now = DateTime.now().toUtc();
    await (_db.update(_db.pockets)
          ..where((t) => t.id.equals(existing.id) & t.userId.equals(userId)))
        .write(
      PocketsCompanion(
        groupId: groupId != null ? Value(groupId) : const Value.absent(),
        name: trimmedName != null ? Value(trimmedName) : const Value.absent(),
        currencyCode: normalizedCurrency != null
            ? Value(normalizedCurrency)
            : const Value.absent(),
        pocketType:
            pocketType != null ? Value(pocketType) : const Value.absent(),
        initialBalanceMinor: initialBalanceMinor != null
            ? Value(initialBalanceMinor)
            : const Value.absent(),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );

    return (_db.select(_db.pockets)..where((t) => t.id.equals(existing.id)))
        .getSingle();
  }

  /// Soft-deletes a pocket locally and marks it dirty.
  ///
  /// Throws [PluangReadOnlyException] if the pocket is `investment_pluang`
  /// while Pluang sync is enabled for the user.
  Future<void> softDeletePocket({
    required String userId,
    required String pocketId,
  }) async {
    final existing = await _requireActivePocket(userId, pocketId);
    if (existing.pocketType == PocketTypes.investmentPluang &&
        await _isPluangEnabled(userId)) {
      throw const PluangReadOnlyException();
    }

    final now = DateTime.now().toUtc();
    await (_db.update(_db.pockets)
          ..where((t) => t.id.equals(existing.id) & t.userId.equals(userId)))
        .write(
      PocketsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );
  }

  Future<int> _nextGroupSortOrder(String userId) async {
    final existing = await (_db.select(_db.pocketGroups)
          ..where((t) => t.userId.equals(userId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.sortOrder)])
          ..limit(1))
        .getSingleOrNull();
    return existing == null ? 0 : existing.sortOrder + 1;
  }

  Future<PocketGroupRecord> _requireActiveGroup(
    String userId,
    String groupId,
  ) async {
    final group = await (_db.select(_db.pocketGroups)
          ..where(
            (t) =>
                t.id.equals(groupId) &
                t.userId.equals(userId) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (group == null) {
      throw NotFoundException('Pocket group not found: $groupId');
    }
    return group;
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

  Future<bool> _isPluangEnabled(String userId) async {
    final user = await (_db.select(_db.users)
          ..where((t) => t.id.equals(userId)))
        .getSingleOrNull();
    return user?.pluangEnabled ?? false;
  }
}
