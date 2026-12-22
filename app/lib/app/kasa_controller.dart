import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:kasa_app/core/cycle.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/export/export_service.dart';
import 'package:kasa_app/data/repositories/analytics_repository.dart';
import 'package:kasa_app/data/repositories/category_repository.dart';
import 'package:kasa_app/data/repositories/pocket_repository.dart';
import 'package:kasa_app/data/repositories/settings_repository.dart';
import 'package:kasa_app/data/repositories/transaction_repository.dart';
import 'package:kasa_app/data/sync/api_client.dart';
import 'package:kasa_app/data/sync/sync_models.dart';
import 'package:kasa_app/data/sync/sync_service.dart';

/// Primary top-level destinations across Phone, Tablet, and Desktop shells.
enum KasaTab {
  pockets,
  transactions,
  analytics,
  settings,
}

/// Central local-first application controller for Kasa.
///
/// Reads exclusively from Drift SQLite on startup and after mutations; sync
/// and Pluang API calls never block initial screen rendering.
class KasaController extends ChangeNotifier {
  KasaController({
    required this.db,
    required this.apiClient,
    SyncService? syncService,
    ExportService? exportService,
    PocketRepository? pockets,
    CategoryRepository? categories,
    TransactionRepository? transactions,
    AnalyticsRepository? analytics,
    SettingsRepository? settings,
    FlutterSecureStorage? secureStorage,
    bool enableSecureStorage = true,
    bool? isWebOverride,
    bool? devAuthEnabledOverride,
    String? googleWebClientIdOverride,
  })  : _ownsSyncService = syncService == null,
        syncService = syncService ?? SyncService(db: db, apiClient: apiClient),
        exportService = exportService ?? ExportService(db),
        pockets = pockets ?? PocketRepository(db),
        categories = categories ?? CategoryRepository(db),
        transactions = transactions ?? TransactionRepository(db),
        analytics = analytics ?? AnalyticsRepository(db),
        settings = settings ?? SettingsRepository(db),
        _secureStorage = secureStorage ?? const FlutterSecureStorage(),
        _enableSecureStorage = enableSecureStorage,
        _isWeb = isWebOverride ?? kIsWeb,
        _devAuthEnabledOverride = devAuthEnabledOverride,
        _googleWebClientIdOverride = googleWebClientIdOverride;

  static const String _jwtStorageKey = 'kasa_jwt_token';
  static const String _themeModeStorageKey = 'theme_mode';
  static const bool _hasEnvDevAuth = bool.hasEnvironment('ENABLE_DEV_AUTH');
  static const bool _envDevAuthEnabled = bool.fromEnvironment(
    'ENABLE_DEV_AUTH',
    defaultValue: false,
  );
  static const String _envGoogleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );

  final AppDatabase db;
  final KasaApiClient apiClient;
  final SyncService syncService;
  final ExportService exportService;
  final PocketRepository pockets;
  final CategoryRepository categories;
  final TransactionRepository transactions;
  final AnalyticsRepository analytics;
  final SettingsRepository settings;

  final bool _ownsSyncService;
  final FlutterSecureStorage _secureStorage;
  final bool _enableSecureStorage;
  final bool _isWeb;
  final bool? _devAuthEnabledOverride;
  final String? _googleWebClientIdOverride;

  String? _memoryToken;
  UserRecord? _currentUser;
  bool _isInitialized = false;
  bool _isAppLocked = false;
  bool _privacyMode = false;
  bool _webStartPrivate = false;
  bool _appLockEnabled = false;
  ThemeMode _themeMode = ThemeMode.system;
  KasaTab _activeTab = KasaTab.pockets;
  TimeframePreset _timeframePreset = TimeframePreset.activeCycle;
  DateRange? _customDateRange;
  String? _selectedPocketId;
  SyncStatus _syncStatus = SyncStatus.synced;
  DateTime? _lastSyncedAt;
  String _pluangStatus = 'not_connected';
  DateTime? _pluangLastSyncedAt;
  String? _pluangError;
  String? _authError;
  bool _isBusyAuth = false;
  bool _disposed = false;

  StreamSubscription<SyncStatus>? _syncStatusSub;
  StreamSubscription<UserRecord?>? _userSub;
  StreamSubscription<DateTime?>? _lastSyncedSub;

  UserRecord? get currentUser => _currentUser;
  String? get userId => _currentUser?.id;
  bool get isInitialized => _isInitialized;
  bool get isSignedIn => _currentUser != null;
  bool get isAppLocked => _isAppLocked;
  bool get privacyMode => _privacyMode;
  bool get webStartPrivate => _webStartPrivate;
  bool get appLockEnabled => _appLockEnabled;
  ThemeMode get themeMode => _themeMode;
  KasaTab get activeTab => _activeTab;
  TimeframePreset get timeframePreset => _timeframePreset;
  DateRange? get customDateRange => _customDateRange;
  String? get selectedPocketId => _selectedPocketId;
  SyncStatus get syncStatus => _syncStatus;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String get pluangStatus => _pluangStatus;
  DateTime? get pluangLastSyncedAt => _pluangLastSyncedAt;
  String? get pluangError => _pluangError;
  bool get pluangEnabled => _currentUser?.pluangEnabled ?? false;
  bool get devAuthEnabled =>
      _devAuthEnabledOverride ??
      (_hasEnvDevAuth ? _envDevAuthEnabled : kDebugMode);
  String get googleWebClientId =>
      _googleWebClientIdOverride ?? _envGoogleWebClientId;
  String? get authError => _authError;
  bool get isBusyAuth => _isBusyAuth;
  bool get isWeb => _isWeb;

  /// Resolves the currently selected timeframe preset into a concrete UTC
  /// half-open [DateRange], or `null` when [TimeframePreset.allTime] is active.
  DateRange? activeDateRange({DateTime? nowUtc}) {
    if (_timeframePreset == TimeframePreset.allTime) {
      return null;
    }
    final cycleStartDay = _currentUser?.cycleStartDay ?? 1;
    if (_timeframePreset == TimeframePreset.customRange &&
        _customDateRange == null) {
      return resolveTimeframe(
        TimeframePreset.activeCycle,
        nowUtc: nowUtc ?? DateTime.now().toUtc(),
        cycleStartDay: cycleStartDay,
      );
    }
    return resolveTimeframe(
      _timeframePreset,
      nowUtc: nowUtc ?? DateTime.now().toUtc(),
      cycleStartDay: cycleStartDay,
      customRange: _customDateRange,
    );
  }

  /// Reads the stored JWT token safely without throwing on missing plugins.
  ///
  /// Never logs token contents.
  Future<String?> readAccessToken() async {
    if (!_enableSecureStorage) {
      return _memoryToken;
    }
    try {
      final token = await _secureStorage.read(key: _jwtStorageKey);
      if (token != null && token.isNotEmpty) {
        _memoryToken = token;
      }
      return token ?? _memoryToken;
    } on MissingPluginException {
      return _memoryToken;
    } on PlatformException {
      return _memoryToken;
    }
  }

  Future<void> _writeAccessToken(String token) async {
    _memoryToken = token;
    if (!_enableSecureStorage) {
      return;
    }
    try {
      await _secureStorage.write(key: _jwtStorageKey, value: token);
    } on MissingPluginException {
      debugPrint(
          'KasaController: secure storage unavailable; using memory token.');
    } on PlatformException {
      debugPrint(
          'KasaController: secure storage write failed; using memory token.');
    }
  }

  Future<void> _deleteAccessToken() async {
    _memoryToken = null;
    if (!_enableSecureStorage) {
      return;
    }
    try {
      await _secureStorage.delete(key: _jwtStorageKey);
    } on MissingPluginException {
      debugPrint('KasaController: secure storage unavailable during sign-out.');
    } on PlatformException {
      debugPrint(
          'KasaController: secure storage delete failed during sign-out.');
    }
  }

  /// Loads persisted local preferences and active session from Drift SQLite.
  ///
  /// Performs zero blocking network requests. Background sync runs only after
  /// local state is ready and listeners are notified.
  Future<void> initialize() async {
    _syncStatus = syncService.currentStatus;
    await _syncStatusSub?.cancel();
    _syncStatusSub = syncService.statusStream.listen((status) {
      if (_syncStatus == status) return;
      _syncStatus = status;
      _safeNotify();
    });

    final storedWebPrivate = await settings.getWebStartPrivate();
    final storedPrivacy = await settings.getPrivacyModeEnabled();
    final storedAppLock = await settings.getAppLockEnabled();
    final storedTheme = await settings.getValue(_themeModeStorageKey);
    final storedPluangStatus = await settings.getPluangStatus();
    final storedPluangSynced = await settings.getPluangLastSyncedAt();
    final activeUserId = await settings.getActiveUserId();

    _webStartPrivate = storedWebPrivate;
    _privacyMode = _isWeb && storedWebPrivate ? true : storedPrivacy;
    _appLockEnabled = storedAppLock;
    _themeMode = _parseThemeMode(storedTheme);
    _pluangStatus =
        (storedPluangStatus != null && storedPluangStatus.isNotEmpty)
            ? storedPluangStatus
            : 'not_connected';
    _pluangLastSyncedAt = storedPluangSynced;

    if (activeUserId != null && activeUserId.isNotEmpty) {
      final user = await settings.getUser(activeUserId);
      if (user != null) {
        _currentUser = user;
        _lastSyncedAt = await settings.getLastSyncedAt(user.id);
        _isAppLocked = _appLockEnabled && !_isWeb;
        _attachUserStreams(user.id);
      }
    }

    _isInitialized = true;
    _safeNotify();

    // Trigger silent background sync only when signed in with an active token.
    if (_currentUser != null) {
      final token = await readAccessToken();
      if (token != null && token.isNotEmpty && !_disposed) {
        unawaited(syncNow());
        if (_currentUser!.pluangEnabled) {
          unawaited(refreshPluangStatus());
        }
      }
    }
  }

  /// Authenticates via the backend dev-bypass endpoint (`POST /api/v1/auth/dev`).
  ///
  /// Surfaces a clear inline error if the backend is offline or rejects login.
  void warmUpBackend() {
    unawaited(apiClient.warmUp());
  }

  void setAuthError(String? message) {
    _authError = message;
    _safeNotify();
  }

  Future<bool> signInWithDev({
    required String email,
    String? displayName,
  }) async {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || !trimmedEmail.contains('@')) {
      _authError = 'Enter a valid email address.';
      _safeNotify();
      return false;
    }

    final trimmedName = displayName?.trim();
    _isBusyAuth = true;
    _authError = null;
    _safeNotify();

    try {
      final response = await apiClient.authWithDev(
        email: trimmedEmail,
        displayName: (trimmedName != null && trimmedName.isNotEmpty)
            ? trimmedName
            : null,
      );
      await _completeAuthSession(
        userId: response.userId,
        accessToken: response.accessToken,
        email: response.email,
        displayName: response.displayName,
        baseCurrency: response.baseCurrency,
        cycleStartDay: response.cycleStartDay,
        pluangEnabled: response.pluangEnabled,
        fallbackSubPrefix: 'dev',
      );
      return true;
    } on ApiException catch (error) {
      _authError = error.message;
      return false;
    } on TimeoutException {
      _authError =
          'Kasa backend at ${apiClient.baseUrl} is waking up or unreachable (free-tier cold start can take ~30–60s). Please try again in a moment.';
      return false;
    } on http.ClientException {
      _authError =
          'Could not reach Kasa backend at ${apiClient.baseUrl}. Ensure the server is running and try again.';
      return false;
    } catch (error) {
      if (_isSocketLikeError(error)) {
        _authError =
            'Could not reach Kasa backend at ${apiClient.baseUrl}. Ensure the server is running and try again.';
      } else {
        _authError = 'Sign-in failed: $error';
      }
      return false;
    } finally {
      _isBusyAuth = false;
      _safeNotify();
    }
  }

  /// Authenticates with a verified Google OIDC `id_token`.
  Future<bool> signInWithGoogleIdToken(String idToken) async {
    final trimmedToken = idToken.trim();
    if (trimmedToken.isEmpty) {
      _authError = 'Missing Google ID token.';
      _safeNotify();
      return false;
    }

    _isBusyAuth = true;
    _authError = null;
    _safeNotify();

    try {
      final response = await apiClient.authWithGoogle(trimmedToken);
      await _completeAuthSession(
        userId: response.userId,
        accessToken: response.accessToken,
        email: response.email,
        displayName: response.displayName,
        baseCurrency: response.baseCurrency,
        cycleStartDay: response.cycleStartDay,
        pluangEnabled: response.pluangEnabled,
        fallbackSubPrefix: 'google',
      );
      return true;
    } on ApiException catch (error) {
      _authError = error.message;
      return false;
    } on TimeoutException {
      _authError =
          'Kasa backend at ${apiClient.baseUrl} is waking up or unreachable (free-tier cold start can take ~30–60s). Please try again in a moment.';
      return false;
    } on http.ClientException {
      _authError =
          'Could not reach Kasa backend at ${apiClient.baseUrl}. Ensure the server is running and try again.';
      return false;
    } catch (error) {
      if (_isSocketLikeError(error)) {
        _authError =
            'Could not reach Kasa backend at ${apiClient.baseUrl}. Ensure the server is running and try again.';
      } else {
        _authError = 'Google sign-in failed: $error';
      }
      return false;
    } finally {
      _isBusyAuth = false;
      _safeNotify();
    }
  }

  Future<void> _completeAuthSession({
    required String userId,
    required String accessToken,
    required String email,
    required String displayName,
    required String baseCurrency,
    required int cycleStartDay,
    required bool pluangEnabled,
    required String fallbackSubPrefix,
  }) async {
    await _writeAccessToken(accessToken);

    final existing = await settings.getUser(userId);
    final savedUser = await settings.upsertLocalUser(
      id: userId,
      googleSub: existing?.googleSub ?? '$fallbackSubPrefix:$userId',
      email: email,
      displayName: displayName,
      baseCurrency: baseCurrency,
      cycleStartDay: cycleStartDay,
      pluangEnabled: pluangEnabled,
      createdAt: existing?.createdAt,
      isDirty: false,
    );

    await settings.setActiveUserId(savedUser.id);
    _currentUser = savedUser;
    _lastSyncedAt = await settings.getLastSyncedAt(savedUser.id);
    _selectedPocketId = null;
    _isAppLocked = false;
    _authError = null;
    _attachUserStreams(savedUser.id);
    _safeNotify();

    // Non-blocking background sync after local session commit.
    unawaited(syncNow());
    if (savedUser.pluangEnabled) {
      unawaited(refreshPluangStatus());
    }
  }

  /// Signs out of the active session while retaining encrypted/offline SQLite data.
  Future<void> signOut() async {
    await _userSub?.cancel();
    _userSub = null;
    await _lastSyncedSub?.cancel();
    _lastSyncedSub = null;

    await _deleteAccessToken();
    await settings.setActiveUserId(null);

    _currentUser = null;
    _selectedPocketId = null;
    _lastSyncedAt = null;
    _isAppLocked = false;
    _authError = null;
    _pluangError = null;
    _activeTab = KasaTab.pockets;
    _safeNotify();
  }

  void setTab(KasaTab tab) {
    if (_activeTab == tab) return;
    _activeTab = tab;
    _safeNotify();
  }

  void selectPocket(String? pocketId) {
    if (_selectedPocketId == pocketId) return;
    _selectedPocketId = pocketId;
    _safeNotify();
  }

  void setTimeframe(TimeframePreset preset, {DateRange? customRange}) {
    _timeframePreset = preset;
    if (preset == TimeframePreset.customRange && customRange != null) {
      _customDateRange = customRange.toUtc();
    }
    _safeNotify();
  }

  void clearAuthError() {
    if (_authError == null) return;
    _authError = null;
    _safeNotify();
  }

  Future<void> togglePrivacyMode() async {
    _privacyMode = !_privacyMode;
    _safeNotify();
    await settings.setPrivacyModeEnabled(_privacyMode);
  }

  Future<void> setWebStartPrivate(bool value) async {
    _webStartPrivate = value;
    _safeNotify();
    await settings.setWebStartPrivate(value);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    _safeNotify();
    await settings.setValue(_themeModeStorageKey, _serializeThemeMode(mode));
  }

  Future<void> toggleThemeMode({Brightness? currentBrightness}) async {
    final isCurrentlyDark = currentBrightness != null
        ? currentBrightness == Brightness.dark
        : _themeMode == ThemeMode.dark;
    final next = isCurrentlyDark ? ThemeMode.light : ThemeMode.dark;
    await setThemeMode(next);
  }

  Future<void> setAppLockEnabled(bool value) async {
    _appLockEnabled = value;
    if (!value) {
      _isAppLocked = false;
    }
    _safeNotify();
    await settings.setAppLockEnabled(value);
  }

  void lockApp() {
    if (!isSignedIn || !_appLockEnabled) return;
    if (_isAppLocked) return;
    _isAppLocked = true;
    _safeNotify();
  }

  void unlockApp() {
    if (!_isAppLocked) return;
    _isAppLocked = false;
    _safeNotify();
  }

  /// Triggers an offline-first push-then-pull sync cycle for the active user.
  Future<SyncResult> syncNow() async {
    final uid = userId;
    if (uid == null) {
      return const SyncResult(
        status: SyncStatus.offline,
        pushedCount: 0,
        pulledCount: 0,
        errorMessage: 'Sign in to sync across devices.',
      );
    }

    final result = await syncService.syncNow(userId: uid);
    if (result.syncedAt != null) {
      _lastSyncedAt = result.syncedAt!.toUtc();
    }
    _syncStatus = result.status;
    _safeNotify();
    return result;
  }

  /// Enables or disables the optional Pluang Investment Auto-Sync module.
  Future<void> togglePluang(bool enabled) async {
    final uid = userId;
    if (uid == null) {
      return;
    }
    _pluangError = null;
    try {
      final statusDto = await apiClient.togglePluang(enabled);
      await _applyPluangStatusDto(uid, statusDto);
    } on ApiException catch (error) {
      _pluangError = error.message;
      _safeNotify();
      rethrow;
    } on TimeoutException {
      _pluangError = 'Could not reach server to update Pluang sync.';
      _safeNotify();
      rethrow;
    } on http.ClientException {
      _pluangError = 'Network unavailable. Could not update Pluang sync.';
      _safeNotify();
      rethrow;
    }
  }

  /// Requests an immediate Pluang portfolio sync from the backend.
  ///
  /// On `401 invalid_token` / `invalid_grant`, transitions `pluangStatus` to
  /// `'expired'` while keeping cached offline balances visible.
  Future<void> syncPluangNow() async {
    final uid = userId;
    if (uid == null) return;
    _pluangError = null;
    try {
      final res = await apiClient.syncPluangNow();
      _pluangStatus = res.status;
      _pluangLastSyncedAt = res.lastSyncedAt?.toUtc() ?? _pluangLastSyncedAt;
      await settings.setPluangStatus(_pluangStatus);
      await settings.setPluangLastSyncedAt(_pluangLastSyncedAt);
      _safeNotify();
      unawaited(syncNow());
    } on ApiException catch (error) {
      if (_isPluangTokenExpired(error)) {
        _pluangStatus = 'expired';
        _pluangError = 'Pluang session expired. Reconnect to resume auto-sync.';
        await settings.setPluangStatus('expired');
        _safeNotify();
        return;
      }
      _pluangError = error.message;
      _safeNotify();
      rethrow;
    } on TimeoutException {
      _pluangError = 'Pluang sync timed out. Cached balances remain visible.';
      _safeNotify();
    } on http.ClientException {
      _pluangError = 'Offline. Cached Pluang balances remain visible.';
      _safeNotify();
    }
  }

  /// Starts the Pluang OAuth 2.1 + PKCE authorization flow and returns the
  /// authorization URL from the backend, or `null` when unavailable.
  Future<String?> startPluangConnect() async {
    _pluangError = null;
    try {
      final connect = await apiClient.startPluangConnect();
      return connect.authorizationUrl;
    } on ApiException catch (error) {
      _pluangError = error.message;
      _safeNotify();
      return null;
    } on TimeoutException {
      _pluangError = 'Could not reach server to start Pluang authorization.';
      _safeNotify();
      return null;
    } on http.ClientException {
      _pluangError = 'Offline. Connect to the internet to link Pluang.';
      _safeNotify();
      return null;
    }
  }

  /// Fetches live Pluang connection status and mirrors it to local SQLite.
  Future<void> refreshPluangStatus() async {
    final uid = userId;
    if (uid == null) return;
    try {
      final statusDto = await apiClient.getPluangStatus();
      _pluangError = null;
      await _applyPluangStatusDto(uid, statusDto);
    } on ApiException catch (error) {
      if (_isPluangTokenExpired(error)) {
        _pluangStatus = 'expired';
        await settings.setPluangStatus('expired');
        _safeNotify();
      } else {
        _pluangError = error.message;
        _safeNotify();
      }
    } on TimeoutException {
      debugPrint('KasaController: Pluang status refresh timed out.');
    } on http.ClientException {
      debugPrint(
          'KasaController: Pluang status refresh skipped while offline.');
    }
  }

  Future<void> _applyPluangStatusDto(
    String uid,
    PluangStatusDto statusDto,
  ) async {
    _pluangStatus = statusDto.status;
    _pluangLastSyncedAt = statusDto.lastSyncedAt?.toUtc();
    await settings.setPluangStatus(_pluangStatus);
    await settings.setPluangLastSyncedAt(_pluangLastSyncedAt);

    final existing = await settings.getUser(uid);
    if (existing != null && existing.pluangEnabled != statusDto.enabled) {
      final updated = await settings.upsertLocalUser(
        id: existing.id,
        googleSub: existing.googleSub,
        email: existing.email,
        displayName: existing.displayName,
        baseCurrency: existing.baseCurrency,
        cycleStartDay: existing.cycleStartDay,
        pluangEnabled: statusDto.enabled,
        createdAt: existing.createdAt,
        updatedAt: DateTime.now().toUtc(),
        isDirty: false,
      );
      _currentUser = updated;
    }
    _safeNotify();
  }

  bool _isPluangTokenExpired(ApiException error) {
    if (error.statusCode != 401) return false;
    final code = error.code.toLowerCase();
    final message = error.message.toLowerCase();
    return code.contains('invalid_token') ||
        code.contains('invalid_grant') ||
        code.contains('expired') ||
        message.contains('invalid_token') ||
        message.contains('invalid_grant');
  }

  void _attachUserStreams(String uid) {
    _userSub?.cancel();
    _userSub = settings.watchUser(uid).listen((user) {
      if (user == null) return;
      _currentUser = user;
      _safeNotify();
    });

    _lastSyncedSub?.cancel();
    _lastSyncedSub = settings.watchLastSyncedAt(uid).listen((timestamp) {
      _lastSyncedAt = timestamp;
      _safeNotify();
    });
  }

  ThemeMode _parseThemeMode(String? raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }

  String _serializeThemeMode(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  bool _isSocketLikeError(Object error) {
    final typeName = error.runtimeType.toString();
    return typeName.contains('SocketException') ||
        typeName.contains('HandshakeException');
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _syncStatusSub?.cancel();
    _userSub?.cancel();
    _lastSyncedSub?.cancel();
    if (_ownsSyncService) {
      syncService.dispose();
    }
    super.dispose();
  }
}
