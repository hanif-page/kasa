import 'dart:async';

import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;

import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/sync/api_client.dart';
import 'package:kasa_app/data/sync/sync_models.dart';

enum SyncStatus { synced, syncing, offline, error }

class SyncResult {
  const SyncResult({
    required this.status,
    required this.pushedCount,
    required this.pulledCount,
    this.syncedAt,
    this.errorMessage,
  });

  final SyncStatus status;
  final int pushedCount;
  final int pulledCount;
  final DateTime? syncedAt;
  final String? errorMessage;
}

class _DirtySnapshot {
  const _DirtySnapshot({
    required this.user,
    required this.pocketGroups,
    required this.pockets,
    required this.categories,
    required this.transactions,
    required this.pocketValuations,
  });

  final UserRecord? user;
  final List<PocketGroupRecord> pocketGroups;
  final List<PocketRecord> pockets;
  final List<CategoryRecord> categories;
  final List<TransactionRecord> transactions;
  final List<PocketValuationRecord> pocketValuations;

  SyncPushRequestDto toRequestDto() => SyncPushRequestDto(
        userSettings: user == null
            ? null
            : UserSettingsDto(
                displayName: user!.displayName,
                baseCurrency: user!.baseCurrency,
                cycleStartDay: user!.cycleStartDay,
                pluangEnabled: user!.pluangEnabled,
                updatedAt: user!.updatedAt.toUtc(),
              ),
        pocketGroups: pocketGroups
            .map(
              (g) => PocketGroupDto(
                id: g.id,
                name: g.name,
                sortOrder: g.sortOrder,
                updatedAt: g.updatedAt.toUtc(),
                deletedAt: g.deletedAt?.toUtc(),
              ),
            )
            .toList(),
        pockets: pockets
            .map(
              (p) => PocketDto(
                id: p.id,
                groupId: p.groupId,
                name: p.name,
                currencyCode: p.currencyCode,
                pocketType: p.pocketType,
                initialBalanceMinor: p.initialBalanceMinor,
                updatedAt: p.updatedAt.toUtc(),
                deletedAt: p.deletedAt?.toUtc(),
              ),
            )
            .toList(),
        categories: categories
            .map(
              (c) => CategoryDto(
                id: c.id,
                name: c.name,
                kind: c.kind,
                icon: c.icon,
                colorHex: c.colorHex,
                sortOrder: c.sortOrder,
                updatedAt: c.updatedAt.toUtc(),
                deletedAt: c.deletedAt?.toUtc(),
              ),
            )
            .toList(),
        transactions: transactions
            .map(
              (t) => TransactionDto(
                id: t.id,
                pocketId: t.pocketId,
                txType: t.type,
                amountMinor: t.amountMinor,
                categoryId: t.categoryId,
                transferGroupId: t.transferGroupId,
                note: t.note,
                occurredAt: t.occurredAt.toUtc(),
                updatedAt: t.updatedAt.toUtc(),
                deletedAt: t.deletedAt?.toUtc(),
              ),
            )
            .toList(),
        pocketValuations: pocketValuations
            .map(
              (v) => PocketValuationDto(
                id: v.id,
                pocketId: v.pocketId,
                recordedDate: v.recordedDate,
                marketValueMinor: v.marketValueMinor,
                usdValueCents: v.usdValueCents,
                fxRateIdr: v.fxRateIdr,
                updatedAt: v.updatedAt.toUtc(),
              ),
            )
            .toList(),
      );
}

/// Offline-first background sync engine for Kasa.
///
/// Never throws network/API failures to UI callers — reports status via
/// [statusStream] and returns a structured [SyncResult].
class SyncService {
  SyncService({required AppDatabase db, required KasaApiClient apiClient})
      : _db = db,
        _apiClient = apiClient;

  final AppDatabase _db;
  final KasaApiClient _apiClient;
  final StreamController<SyncStatus> _statusController =
      StreamController<SyncStatus>.broadcast();

  SyncStatus _currentStatus = SyncStatus.synced;
  Future<SyncResult>? _inFlight;
  bool _disposed = false;

  Stream<SyncStatus> get statusStream => _statusController.stream;

  SyncStatus get currentStatus => _currentStatus;

  static String syncCursorKey(String userId) => 'last_synced_at:$userId';

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _statusController.close();
  }

  void _setStatus(SyncStatus next) {
    _currentStatus = next;
    if (!_disposed && !_statusController.isClosed) {
      _statusController.add(next);
    }
  }

  /// Runs a push-then-pull sync cycle for [userId].
  ///
  /// Overlapping calls reuse the active run so concurrent triggers never race.
  Future<SyncResult> syncNow({required String userId}) {
    final active = _inFlight;
    if (active != null) {
      return active;
    }

    final future = _runSync(userId);
    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
    return future;
  }

  Future<SyncResult> _runSync(String userId) async {
    _setStatus(SyncStatus.syncing);
    var pushedCount = 0;

    try {
      // 1. Collect all locally dirty rows scoped to this user.
      final snapshot = await _collectDirtySnapshot(userId);
      final pushReq = snapshot.toRequestDto();

      // 2. Push dirty batch if non-empty.
      if (!pushReq.isEmpty) {
        final pushRes = await _apiClient.pushSync(pushReq);
        await _clearDirtyIfUnchanged(userId, snapshot);
        pushedCount = pushRes.appliedCount;
      }

      // 3. Pull remote delta since the last persisted cursor.
      final since = await _readCursor(userId);
      final pullRes = await _apiClient.pullSync(since: since);

      // 4. Apply remote rows atomically using Last-Write-Wins.
      final pulledCount = await _applyPullResponse(userId, pullRes);

      _setStatus(SyncStatus.synced);
      return SyncResult(
        status: SyncStatus.synced,
        pushedCount: pushedCount,
        pulledCount: pulledCount,
        syncedAt: pullRes.syncedAt.toUtc(),
      );
    } on ApiException catch (error) {
      _setStatus(SyncStatus.error);
      return SyncResult(
        status: SyncStatus.error,
        pushedCount: pushedCount,
        pulledCount: 0,
        errorMessage: '${error.code}: ${error.message}',
      );
    } on TimeoutException catch (error) {
      _setStatus(SyncStatus.offline);
      return SyncResult(
        status: SyncStatus.offline,
        pushedCount: pushedCount,
        pulledCount: 0,
        errorMessage: error.message ?? 'Sync request timed out',
      );
    } on http.ClientException catch (error) {
      _setStatus(SyncStatus.offline);
      return SyncResult(
        status: SyncStatus.offline,
        pushedCount: pushedCount,
        pulledCount: 0,
        errorMessage: error.message,
      );
    } catch (error) {
      if (_isSocketLikeError(error)) {
        _setStatus(SyncStatus.offline);
        return SyncResult(
          status: SyncStatus.offline,
          pushedCount: pushedCount,
          pulledCount: 0,
          errorMessage: 'Network unavailable',
        );
      }
      _setStatus(SyncStatus.error);
      return SyncResult(
        status: SyncStatus.error,
        pushedCount: pushedCount,
        pulledCount: 0,
        errorMessage: error.toString(),
      );
    }
  }

  /// Avoids importing `dart:io` directly so Flutter Web builds remain valid,
  /// while still recognizing `SocketException` / `HandshakeException` thrown by
  /// native HTTP clients or unit tests.
  bool _isSocketLikeError(Object error) {
    final typeName = error.runtimeType.toString();
    return typeName.contains('SocketException') ||
        typeName.contains('HandshakeException');
  }

  Future<_DirtySnapshot> _collectDirtySnapshot(String userId) async {
    final user = await (_db.select(_db.users)
          ..where((t) => t.id.equals(userId) & t.isDirty.equals(true)))
        .getSingleOrNull();

    final pocketGroups = await (_db.select(_db.pocketGroups)
          ..where(
            (t) => t.userId.equals(userId) & t.isDirty.equals(true),
          ))
        .get();

    final pockets = await (_db.select(_db.pockets)
          ..where(
            (t) => t.userId.equals(userId) & t.isDirty.equals(true),
          ))
        .get();

    final categories = await (_db.select(_db.categories)
          ..where(
            (t) => t.userId.equals(userId) & t.isDirty.equals(true),
          ))
        .get();

    final transactions = await (_db.select(_db.transactions)
          ..where(
            (t) => t.userId.equals(userId) & t.isDirty.equals(true),
          ))
        .get();

    final pocketValuations = await (_db.select(_db.pocketValuations)
          ..where(
            (t) => t.userId.equals(userId) & t.isDirty.equals(true),
          ))
        .get();

    return _DirtySnapshot(
      user: user,
      pocketGroups: pocketGroups,
      pockets: pockets,
      categories: categories,
      transactions: transactions,
      pocketValuations: pocketValuations,
    );
  }

  /// Clears `isDirty` ONLY when each row's current local `updatedAt` is still
  /// less than or equal to the snapshot that was pushed, preserving concurrent
  /// offline edits performed while the HTTP push was in flight.
  Future<void> _clearDirtyIfUnchanged(
    String userId,
    _DirtySnapshot snapshot,
  ) async {
    await _db.transaction(() async {
      final user = snapshot.user;
      if (user != null) {
        await (_db.update(_db.users)
              ..where(
                (t) =>
                    t.id.equals(userId) &
                    t.updatedAt.isSmallerOrEqualValue(user.updatedAt),
              ))
            .write(const UsersCompanion(isDirty: Value(false)));
      }

      for (final group in snapshot.pocketGroups) {
        await (_db.update(_db.pocketGroups)
              ..where(
                (t) =>
                    t.id.equals(group.id) &
                    t.userId.equals(userId) &
                    t.updatedAt.isSmallerOrEqualValue(group.updatedAt),
              ))
            .write(const PocketGroupsCompanion(isDirty: Value(false)));
      }

      for (final pocket in snapshot.pockets) {
        await (_db.update(_db.pockets)
              ..where(
                (t) =>
                    t.id.equals(pocket.id) &
                    t.userId.equals(userId) &
                    t.updatedAt.isSmallerOrEqualValue(pocket.updatedAt),
              ))
            .write(const PocketsCompanion(isDirty: Value(false)));
      }

      for (final category in snapshot.categories) {
        await (_db.update(_db.categories)
              ..where(
                (t) =>
                    t.id.equals(category.id) &
                    t.userId.equals(userId) &
                    t.updatedAt.isSmallerOrEqualValue(category.updatedAt),
              ))
            .write(const CategoriesCompanion(isDirty: Value(false)));
      }

      for (final tx in snapshot.transactions) {
        await (_db.update(_db.transactions)
              ..where(
                (t) =>
                    t.id.equals(tx.id) &
                    t.userId.equals(userId) &
                    t.updatedAt.isSmallerOrEqualValue(tx.updatedAt),
              ))
            .write(const TransactionsCompanion(isDirty: Value(false)));
      }

      for (final val in snapshot.pocketValuations) {
        await (_db.update(_db.pocketValuations)
              ..where(
                (t) =>
                    t.id.equals(val.id) &
                    t.userId.equals(userId) &
                    t.updatedAt.isSmallerOrEqualValue(val.updatedAt),
              ))
            .write(const PocketValuationsCompanion(isDirty: Value(false)));
      }
    });
  }

  Future<DateTime?> _readCursor(String userId) async {
    final row = await (_db.select(
      _db.syncState,
    )..where((t) => t.key.equals(syncCursorKey(userId))))
        .getSingleOrNull();
    final raw = row?.value;
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  bool _shouldSkipOverwrite({
    required DateTime localUpdatedAt,
    required bool localIsDirty,
    required DateTime remoteUpdatedAt,
  }) {
    final localUtc = localUpdatedAt.toUtc();
    final remoteUtc = remoteUpdatedAt.toUtc();
    return localUtc.isAfter(remoteUtc) ||
        (localIsDirty && !remoteUtc.isAfter(localUtc));
  }

  Future<int> _applyPullResponse(
    String userId,
    SyncPullResponseDto response,
  ) async {
    var applied = 0;

    await _db.transaction(() async {
      // 1. User settings (including authoritative pluangEnabled mirror).
      final remoteSettings = response.userSettings;
      if (remoteSettings != null) {
        final localUser = await (_db.select(
          _db.users,
        )..where((t) => t.id.equals(userId)))
            .getSingleOrNull();
        if (localUser != null) {
          final skipSettings = _shouldSkipOverwrite(
            localUpdatedAt: localUser.updatedAt,
            localIsDirty: localUser.isDirty,
            remoteUpdatedAt: remoteSettings.updatedAt,
          );
          if (skipSettings) {
            // Backend owns pluang_enabled via /api/v1/pluang/toggle; mirror it
            // without discarding local unsynced profile/cycle edits.
            if (localUser.pluangEnabled != remoteSettings.pluangEnabled) {
              await (_db.update(_db.users)..where((t) => t.id.equals(userId)))
                  .write(
                UsersCompanion(
                  pluangEnabled: Value(remoteSettings.pluangEnabled),
                ),
              );
            }
          } else {
            await (_db.update(_db.users)..where((t) => t.id.equals(userId)))
                .write(
              UsersCompanion(
                displayName: Value(remoteSettings.displayName),
                baseCurrency: Value(remoteSettings.baseCurrency),
                cycleStartDay: Value(remoteSettings.cycleStartDay),
                pluangEnabled: Value(remoteSettings.pluangEnabled),
                updatedAt: Value(remoteSettings.updatedAt.toUtc()),
                isDirty: const Value(false),
              ),
            );
            applied++;
          }
        }
      }

      // 2. Pocket groups (before pockets for FK integrity).
      for (final remote in response.pocketGroups) {
        final local = await (_db.select(
          _db.pocketGroups,
        )..where((t) => t.id.equals(remote.id)))
            .getSingleOrNull();
        if (local != null &&
            (local.userId != userId ||
                _shouldSkipOverwrite(
                  localUpdatedAt: local.updatedAt,
                  localIsDirty: local.isDirty,
                  remoteUpdatedAt: remote.updatedAt,
                ))) {
          continue;
        }
        await _db.into(_db.pocketGroups).insertOnConflictUpdate(
              PocketGroupsCompanion.insert(
                id: remote.id,
                userId: userId,
                name: remote.name,
                sortOrder: Value(remote.sortOrder),
                updatedAt: remote.updatedAt.toUtc(),
                deletedAt: Value(remote.deletedAt?.toUtc()),
                isDirty: const Value(false),
              ),
            );
        applied++;
      }

      // 3. Pockets (before transactions and valuations for FK integrity).
      for (final remote in response.pockets) {
        final local = await (_db.select(
          _db.pockets,
        )..where((t) => t.id.equals(remote.id)))
            .getSingleOrNull();
        if (local != null &&
            (local.userId != userId ||
                _shouldSkipOverwrite(
                  localUpdatedAt: local.updatedAt,
                  localIsDirty: local.isDirty,
                  remoteUpdatedAt: remote.updatedAt,
                ))) {
          continue;
        }
        await _db.into(_db.pockets).insertOnConflictUpdate(
              PocketsCompanion.insert(
                id: remote.id,
                userId: userId,
                groupId: remote.groupId,
                name: remote.name,
                currencyCode: Value(remote.currencyCode),
                pocketType: Value(remote.pocketType),
                initialBalanceMinor: Value(remote.initialBalanceMinor),
                updatedAt: remote.updatedAt.toUtc(),
                deletedAt: Value(remote.deletedAt?.toUtc()),
                isDirty: const Value(false),
              ),
            );
        applied++;
      }

      // 4. Categories (before transactions for FK integrity).
      for (final remote in response.categories) {
        final local = await (_db.select(
          _db.categories,
        )..where((t) => t.id.equals(remote.id)))
            .getSingleOrNull();
        if (local != null &&
            (local.userId != userId ||
                _shouldSkipOverwrite(
                  localUpdatedAt: local.updatedAt,
                  localIsDirty: local.isDirty,
                  remoteUpdatedAt: remote.updatedAt,
                ))) {
          continue;
        }
        await _db.into(_db.categories).insertOnConflictUpdate(
              CategoriesCompanion.insert(
                id: remote.id,
                userId: userId,
                name: remote.name,
                kind: remote.kind,
                icon: Value(remote.icon),
                colorHex: Value(remote.colorHex),
                sortOrder: Value(remote.sortOrder),
                updatedAt: remote.updatedAt.toUtc(),
                deletedAt: Value(remote.deletedAt?.toUtc()),
                isDirty: const Value(false),
              ),
            );
        applied++;
      }

      // 5. Transactions.
      for (final remote in response.transactions) {
        final local = await (_db.select(
          _db.transactions,
        )..where((t) => t.id.equals(remote.id)))
            .getSingleOrNull();
        if (local != null &&
            (local.userId != userId ||
                _shouldSkipOverwrite(
                  localUpdatedAt: local.updatedAt,
                  localIsDirty: local.isDirty,
                  remoteUpdatedAt: remote.updatedAt,
                ))) {
          continue;
        }
        await _db.into(_db.transactions).insertOnConflictUpdate(
              TransactionsCompanion.insert(
                id: remote.id,
                userId: userId,
                pocketId: remote.pocketId,
                type: remote.txType,
                amountMinor: remote.amountMinor,
                categoryId: Value(remote.categoryId),
                transferGroupId: Value(remote.transferGroupId),
                note: Value(remote.note),
                occurredAt: remote.occurredAt.toUtc(),
                updatedAt: remote.updatedAt.toUtc(),
                deletedAt: Value(remote.deletedAt?.toUtc()),
                isDirty: const Value(false),
              ),
            );
        applied++;
      }

      // 6. Pocket valuations.
      for (final remote in response.pocketValuations) {
        final local = await (_db.select(
          _db.pocketValuations,
        )..where((t) => t.id.equals(remote.id)))
            .getSingleOrNull();
        if (local != null &&
            (local.userId != userId ||
                _shouldSkipOverwrite(
                  localUpdatedAt: local.updatedAt,
                  localIsDirty: local.isDirty,
                  remoteUpdatedAt: remote.updatedAt,
                ))) {
          continue;
        }
        await _db.into(_db.pocketValuations).insertOnConflictUpdate(
              PocketValuationsCompanion.insert(
                id: remote.id,
                userId: userId,
                pocketId: remote.pocketId,
                recordedDate: remote.recordedDate,
                marketValueMinor: remote.marketValueMinor,
                usdValueCents: Value(remote.usdValueCents),
                fxRateIdr: Value(remote.fxRateIdr),
                updatedAt: remote.updatedAt.toUtc(),
                isDirty: const Value(false),
              ),
            );
        applied++;
      }

      // 7. Persist server sync cursor atomically with the pulled batch.
      final syncedAtUtc = response.syncedAt.toUtc();
      await _db.into(_db.syncState).insertOnConflictUpdate(
            SyncStateCompanion.insert(
              key: syncCursorKey(userId),
              value: Value(formatUtcIso8601(syncedAtUtc)),
              updatedAt: syncedAtUtc,
            ),
          );
    });

    return applied;
  }
}
