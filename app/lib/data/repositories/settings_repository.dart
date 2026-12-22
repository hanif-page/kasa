import 'package:drift/drift.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';

/// Well-known keys stored in the local-only `sync_state` key-value table.
abstract final class SyncStateKeys {
  static const String privacyModeEnabled = 'privacy_mode_enabled';
  static const String webStartPrivate = 'web_start_private';
  static const String appLockEnabled = 'app_lock_enabled';
  static const String pluangStatus = 'pluang_status';
  static const String pluangLastSyncedAt = 'pluang_last_synced_at';
  static const String activeUserId = 'active_user_id';
  static const String lastSyncedAt = 'last_synced_at';

  /// Returns the per-user sync cursor key matching `SyncService.syncCursorKey`.
  static String lastSyncedAtForUser(String userId) => '$lastSyncedAt:$userId';
}

/// Local-first Drift repository for user profile settings and local `SyncState` KV flags.
class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  /// Watches the local user record for [userId].
  Stream<UserRecord?> watchUser(String userId) {
    return (_db.select(_db.users)..where((t) => t.id.equals(userId)))
        .watchSingleOrNull();
  }

  /// Fetches the local user record for [userId], if present.
  Future<UserRecord?> getUser(String userId) {
    return (_db.select(_db.users)..where((t) => t.id.equals(userId)))
        .getSingleOrNull();
  }

  /// Upserts a user profile pulled from auth or sync.
  ///
  /// Defaults `isDirty` to `false` because server-pulled records are already synced.
  Future<UserRecord> upsertLocalUser({
    required String id,
    required String googleSub,
    required String email,
    required String displayName,
    String baseCurrency = 'IDR',
    int cycleStartDay = 1,
    bool pluangEnabled = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool isDirty = false,
  }) async {
    if (cycleStartDay < 1 || cycleStartDay > 28) {
      throw ValidationException(
        'cycleStartDay must be between 1 and 28, got $cycleStartDay.',
      );
    }

    final now = DateTime.now().toUtc();
    await _db.into(_db.users).insertOnConflictUpdate(
          UsersCompanion(
            id: Value(id),
            googleSub: Value(googleSub),
            email: Value(email),
            displayName: Value(displayName.trim()),
            baseCurrency: Value(baseCurrency.trim().toUpperCase()),
            cycleStartDay: Value(cycleStartDay),
            pluangEnabled: Value(pluangEnabled),
            createdAt: Value((createdAt ?? now).toUtc()),
            updatedAt: Value((updatedAt ?? now).toUtc()),
            isDirty: Value(isDirty),
          ),
        );

    return (_db.select(_db.users)..where((t) => t.id.equals(id))).getSingle();
  }

  /// Updates user-editable settings locally and marks the user row dirty for sync.
  Future<UserRecord> updateUserSettings(
    String userId, {
    String? displayName,
    String? baseCurrency,
    int? cycleStartDay,
    bool? pluangEnabled,
  }) async {
    final existing = await getUser(userId);
    if (existing == null) {
      throw NotFoundException('User not found: $userId');
    }

    final String? trimmedName;
    if (displayName != null) {
      trimmedName = displayName.trim();
      if (trimmedName.isEmpty) {
        throw const ValidationException('Display name cannot be empty.');
      }
    } else {
      trimmedName = null;
    }

    final String? normalizedCurrency;
    if (baseCurrency != null) {
      normalizedCurrency = baseCurrency.trim().toUpperCase();
      if (normalizedCurrency.isEmpty) {
        throw const ValidationException('Base currency cannot be empty.');
      }
    } else {
      normalizedCurrency = null;
    }

    if (cycleStartDay != null && (cycleStartDay < 1 || cycleStartDay > 28)) {
      throw ValidationException(
        'cycleStartDay must be between 1 and 28, got $cycleStartDay.',
      );
    }

    final now = DateTime.now().toUtc();
    await (_db.update(_db.users)..where((t) => t.id.equals(userId))).write(
      UsersCompanion(
        displayName:
            trimmedName != null ? Value(trimmedName) : const Value.absent(),
        baseCurrency: normalizedCurrency != null
            ? Value(normalizedCurrency)
            : const Value.absent(),
        cycleStartDay:
            cycleStartDay != null ? Value(cycleStartDay) : const Value.absent(),
        pluangEnabled:
            pluangEnabled != null ? Value(pluangEnabled) : const Value.absent(),
        updatedAt: Value(now),
        isDirty: const Value(true),
      ),
    );

    return (_db.select(_db.users)..where((t) => t.id.equals(userId)))
        .getSingle();
  }

  // --- Generic SyncState KV helpers ---

  Future<String?> getValue(String key) async {
    final row = await (_db.select(_db.syncState)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Stream<String?> watchValue(String key) {
    return (_db.select(_db.syncState)..where((t) => t.key.equals(key)))
        .watchSingleOrNull()
        .map((row) => row?.value);
  }

  Future<void> setValue(String key, String? value) async {
    final now = DateTime.now().toUtc();
    await _db.into(_db.syncState).insertOnConflictUpdate(
          SyncStateCompanion(
            key: Value(key),
            value: Value(value),
            updatedAt: Value(now),
          ),
        );
  }

  Future<bool> getBool(String key, {bool defaultValue = false}) async {
    final raw = await getValue(key);
    if (raw == null) {
      return defaultValue;
    }
    return raw.toLowerCase() == 'true';
  }

  Stream<bool> watchBool(String key, {bool defaultValue = false}) {
    return watchValue(key).map((raw) {
      if (raw == null) {
        return defaultValue;
      }
      return raw.toLowerCase() == 'true';
    });
  }

  Future<void> setBool(String key, bool value) {
    return setValue(key, value ? 'true' : 'false');
  }

  Future<DateTime?> getDateTime(String key) async {
    final raw = await getValue(key);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    return DateTime.tryParse(raw)?.toUtc();
  }

  Stream<DateTime?> watchDateTime(String key) {
    return watchValue(key).map((raw) {
      if (raw == null || raw.isEmpty) {
        return null;
      }
      return DateTime.tryParse(raw)?.toUtc();
    });
  }

  Future<void> setDateTime(String key, DateTime? value) {
    return setValue(key, value?.toUtc().toIso8601String());
  }

  // --- Privacy Mode ---

  Future<bool> getPrivacyModeEnabled() =>
      getBool(SyncStateKeys.privacyModeEnabled);

  Stream<bool> watchPrivacyModeEnabled() =>
      watchBool(SyncStateKeys.privacyModeEnabled);

  Future<void> setPrivacyModeEnabled(bool enabled) =>
      setBool(SyncStateKeys.privacyModeEnabled, enabled);

  // --- Web Start Private ---

  Future<bool> getWebStartPrivate() => getBool(SyncStateKeys.webStartPrivate);

  Stream<bool> watchWebStartPrivate() =>
      watchBool(SyncStateKeys.webStartPrivate);

  Future<void> setWebStartPrivate(bool enabled) =>
      setBool(SyncStateKeys.webStartPrivate, enabled);

  // --- App Lock ---

  Future<bool> getAppLockEnabled() => getBool(SyncStateKeys.appLockEnabled);

  Stream<bool> watchAppLockEnabled() => watchBool(SyncStateKeys.appLockEnabled);

  Future<void> setAppLockEnabled(bool enabled) =>
      setBool(SyncStateKeys.appLockEnabled, enabled);

  // --- Pluang Status ---

  Future<String?> getPluangStatus() => getValue(SyncStateKeys.pluangStatus);

  Stream<String?> watchPluangStatus() => watchValue(SyncStateKeys.pluangStatus);

  Future<void> setPluangStatus(String? status) =>
      setValue(SyncStateKeys.pluangStatus, status);

  // --- Pluang Last Synced At ---

  Future<DateTime?> getPluangLastSyncedAt() =>
      getDateTime(SyncStateKeys.pluangLastSyncedAt);

  Stream<DateTime?> watchPluangLastSyncedAt() =>
      watchDateTime(SyncStateKeys.pluangLastSyncedAt);

  Future<void> setPluangLastSyncedAt(DateTime? timestamp) =>
      setDateTime(SyncStateKeys.pluangLastSyncedAt, timestamp);

  // --- Active User ID ---

  Future<String?> getActiveUserId() => getValue(SyncStateKeys.activeUserId);

  Stream<String?> watchActiveUserId() => watchValue(SyncStateKeys.activeUserId);

  Future<void> setActiveUserId(String? userId) =>
      setValue(SyncStateKeys.activeUserId, userId);

  // --- Last Synced At (per-user cursor matching SyncService.syncCursorKey) ---

  Future<DateTime?> getLastSyncedAt(String userId) =>
      getDateTime(SyncStateKeys.lastSyncedAtForUser(userId));

  Stream<DateTime?> watchLastSyncedAt(String userId) =>
      watchDateTime(SyncStateKeys.lastSyncedAtForUser(userId));

  Future<void> setLastSyncedAt(String userId, DateTime? timestamp) =>
      setDateTime(SyncStateKeys.lastSyncedAtForUser(userId), timestamp);
}
