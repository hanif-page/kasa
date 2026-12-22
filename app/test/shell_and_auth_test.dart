import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kasa_app/app/kasa_app.dart';
import 'package:kasa_app/app/kasa_controller.dart';
import 'package:kasa_app/core/cycle.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/sync/api_client.dart';

http.Client _mockClient({
  required Future<http.Response> Function(http.Request request) handler,
}) {
  return MockClient(handler);
}

http.Response _jsonResponse(Map<String, dynamic> body, {int status = 200}) {
  return http.Response(
    jsonEncode(body),
    status,
    headers: const {'content-type': 'application/json'},
  );
}

KasaController _createController({
  required AppDatabase db,
  required http.Client httpClient,
  bool isWeb = false,
  bool devAuthEnabled = true,
  String googleWebClientId = '',
}) {
  late final KasaController controller;
  final apiClient = KasaApiClient(
    baseUrl: 'http://localhost:8080',
    httpClient: httpClient,
    tokenProvider: () => controller.readAccessToken(),
  );
  controller = KasaController(
    db: db,
    apiClient: apiClient,
    enableSecureStorage: false,
    isWebOverride: isWeb,
    devAuthEnabledOverride: devAuthEnabled,
    googleWebClientIdOverride: googleWebClientId,
  );
  return controller;
}

void main() {
  group('KasaController', () {
    test('initializes cleanly from empty Drift SQLite without blocking',
        () async {
      final db = AppDatabase.inMemory();
      final controller = _createController(
        db: db,
        httpClient: _mockClient(
          handler: (_) async => fail('Must not hit network on empty startup'),
        ),
      );

      await controller.initialize();

      expect(controller.isInitialized, isTrue);
      expect(controller.isSignedIn, isFalse);
      expect(controller.isAppLocked, isFalse);
      expect(controller.privacyMode, isFalse);
      expect(controller.pluangStatus, 'not_connected');
      expect(controller.pluangEnabled, isFalse);
      expect(controller.activeTab, KasaTab.pockets);

      controller.dispose();
      await db.close();
    });

    test('signInWithDev persists user locally and triggers background sync',
        () async {
      final db = AppDatabase.inMemory();
      var pullCalled = false;
      final controller = _createController(
        db: db,
        httpClient: _mockClient(
          handler: (request) async {
            if (request.url.path == '/api/v1/auth/dev') {
              return _jsonResponse({
                'access_token': 'test-jwt-token',
                'user_id': '01950000-0000-7000-8000-000000000001',
                'email': 'dev@kasa.local',
                'display_name': 'Dev User',
                'base_currency': 'IDR',
                'cycle_start_day': 25,
                'pluang_enabled': false,
              });
            }
            if (request.url.path == '/api/v1/sync/pull') {
              pullCalled = true;
              return _jsonResponse({
                'synced_at': '2026-12-22T08:00:00Z',
                'user_settings': null,
                'pocket_groups': [],
                'pockets': [],
                'categories': [],
                'transactions': [],
                'pocket_valuations': [],
              });
            }
            return _jsonResponse({
              'error': {'code': 'not_found', 'message': 'nope'}
            }, status: 404);
          },
        ),
      );

      await controller.initialize();
      final ok = await controller.signInWithDev(
        email: 'dev@kasa.local',
        displayName: 'Dev User',
      );
      await Future<void>.delayed(Duration.zero);

      expect(ok, isTrue);
      expect(controller.isSignedIn, isTrue);
      expect(controller.currentUser?.email, 'dev@kasa.local');
      expect(controller.currentUser?.cycleStartDay, 25);
      expect(controller.currentUser?.isDirty, isFalse);
      expect(await controller.readAccessToken(), 'test-jwt-token');
      expect(pullCalled, isTrue);
      expect(controller.authError, isNull);

      final persistedId = await controller.settings.getActiveUserId();
      expect(persistedId, '01950000-0000-7000-8000-000000000001');

      controller.dispose();
      await db.close();
    });

    test('signInWithDev surfaces clear inline error when server is offline',
        () async {
      final db = AppDatabase.inMemory();
      final controller = _createController(
        db: db,
        httpClient: _mockClient(
          handler: (_) async =>
              throw http.ClientException('Connection refused'),
        ),
      );

      await controller.initialize();
      final ok = await controller.signInWithDev(email: 'dev@kasa.local');

      expect(ok, isFalse);
      expect(controller.isSignedIn, isFalse);
      expect(controller.authError, contains('Could not reach Kasa backend'));

      controller.dispose();
      await db.close();
    });

    test('webStartPrivate enables privacy mode on web startup', () async {
      final db = AppDatabase.inMemory();
      final controller = _createController(
        db: db,
        isWeb: true,
        httpClient: _mockClient(
          handler: (_) async => fail('Must not hit network'),
        ),
      );

      await controller.settings.setWebStartPrivate(true);
      await controller.settings.setPrivacyModeEnabled(false);
      await controller.initialize();

      expect(controller.webStartPrivate, isTrue);
      expect(controller.privacyMode, isTrue);

      controller.dispose();
      await db.close();
    });

    test('activeDateRange resolves presets safely including allTime as null',
        () async {
      final db = AppDatabase.inMemory();
      final controller = _createController(
        db: db,
        httpClient: _mockClient(
          handler: (_) async => fail('Must not hit network'),
        ),
      );
      await controller.initialize();
      final now = DateTime.utc(2026, 12, 22);

      final active = controller.activeDateRange(nowUtc: now);
      expect(active, isNotNull);

      controller.setTimeframe(TimeframePreset.allTime);
      expect(controller.activeDateRange(nowUtc: now), isNull);

      final custom = DateRange(
        start: DateTime.utc(2026, 1, 1),
        end: DateTime.utc(2026, 2, 1),
      );
      controller.setTimeframe(TimeframePreset.customRange, customRange: custom);
      expect(controller.activeDateRange(nowUtc: now), custom);

      controller.dispose();
      await db.close();
    });

    test('syncPluangNow transitions to expired on 401 invalid_token', () async {
      final db = AppDatabase.inMemory();
      final controller = _createController(
        db: db,
        httpClient: _mockClient(
          handler: (request) async {
            if (request.url.path == '/api/v1/auth/dev') {
              return _jsonResponse({
                'access_token': 'jwt',
                'user_id': '01950000-0000-7000-8000-000000000002',
                'email': 'pluang@kasa.local',
                'display_name': 'Investor',
                'base_currency': 'IDR',
                'cycle_start_day': 1,
                'pluang_enabled': true,
              });
            }
            if (request.url.path == '/api/v1/pluang/sync') {
              return _jsonResponse(
                {
                  'error': {
                    'code': 'invalid_token',
                    'message': 'Pluang OAuth token expired',
                  },
                },
                status: 401,
              );
            }
            if (request.url.path == '/api/v1/pluang/status') {
              return _jsonResponse({
                'enabled': true,
                'status': 'connected',
                'last_synced_at': null,
                'cached_valuations_count': 0,
              });
            }
            return _jsonResponse({
              'synced_at': '2026-12-22T08:00:00Z',
              'user_settings': null,
              'pocket_groups': [],
              'pockets': [],
              'categories': [],
              'transactions': [],
              'pocket_valuations': [],
            });
          },
        ),
      );

      await controller.initialize();
      await controller.signInWithDev(email: 'pluang@kasa.local');
      await controller.syncPluangNow();

      expect(controller.pluangStatus, 'expired');
      expect(await controller.settings.getPluangStatus(), 'expired');

      controller.dispose();
      await db.close();
    });
  });

  group('AuthScreen & AppLockScreen & AdaptiveShell', () {
    testWidgets('AuthScreen shows Google setup dialog when client ID is empty',
        (tester) async {
      final db = AppDatabase.inMemory();
      final controller = _createController(
        db: db,
        googleWebClientId: '',
        devAuthEnabled: false,
        httpClient: _mockClient(
          handler: (_) async => fail('Must not hit network'),
        ),
      );
      await tester.runAsync(() => controller.initialize());

      await tester.pumpWidget(KasaApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('auth_google_button')), findsOneWidget);
      expect(find.byKey(const Key('auth_dev_email_field')), findsNothing);

      await tester.tap(find.byKey(const Key('auth_google_button')));
      await tester.pumpAndSettle();

      expect(find.text('Google Sign-In Setup Required'), findsOneWidget);
      expect(find.textContaining('GOOGLE_WEB_CLIENT_ID'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await tester.pump(Duration.zero);
      await tester.runAsync(() => db.close());
    });

    testWidgets('AppLockScreen gates signed-in user and unlocks via fallback',
        (tester) async {
      final db = AppDatabase.inMemory();
      final controller = _createController(
        db: db,
        httpClient: _mockClient(
          handler: (_) async => _jsonResponse({
            'synced_at': '2026-12-22T08:00:00Z',
            'user_settings': null,
            'pocket_groups': [],
            'pockets': [],
            'categories': [],
            'transactions': [],
            'pocket_valuations': [],
          }),
        ),
      );
      await tester.runAsync(() async {
        await controller.settings.upsertLocalUser(
          id: '01950000-0000-7000-8000-000000000010',
          googleSub: 'dev:01950000-0000-7000-8000-000000000010',
          email: 'locked@kasa.local',
          displayName: 'Locked User',
        );
        await controller.settings
            .setActiveUserId('01950000-0000-7000-8000-000000000010');
        await controller.settings.setAppLockEnabled(true);
        await controller.initialize();
      });

      expect(controller.isAppLocked, isTrue);

      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(KasaApp(controller: controller));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Kasa is locked'), findsOneWidget);
      await tester
          .tap(find.byKey(const Key('app_lock_fallback_unlock_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(controller.isAppLocked, isFalse);
      expect(find.byKey(const Key('shell_phone')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await tester.pump(Duration.zero);
      await tester.runAsync(() => db.close());
    });

    testWidgets('AdaptiveShell switches between Phone, Tablet, and Desktop',
        (tester) async {
      final db = AppDatabase.inMemory();
      final controller = _createController(
        db: db,
        httpClient: _mockClient(
          handler: (_) async => _jsonResponse({
            'synced_at': '2026-12-22T08:00:00Z',
            'user_settings': null,
            'pocket_groups': [],
            'pockets': [],
            'categories': [],
            'transactions': [],
            'pocket_valuations': [],
          }),
        ),
      );
      await tester.runAsync(() async {
        await controller.settings.upsertLocalUser(
          id: '01950000-0000-7000-8000-000000000020',
          googleSub: 'dev:01950000-0000-7000-8000-000000000020',
          email: 'shell@kasa.local',
          displayName: 'Shell User',
        );
        await controller.settings
            .setActiveUserId('01950000-0000-7000-8000-000000000020');
        await controller.initialize();
      });

      // Phone viewport
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(KasaApp(controller: controller));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('shell_phone')), findsOneWidget);
      expect(find.byKey(const Key('shell_bottom_nav')), findsOneWidget);
      expect(find.byKey(const Key('shell_add_fab')), findsOneWidget);

      // Tablet viewport
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      await tester.pump();
      expect(find.byKey(const Key('shell_tablet')), findsOneWidget);
      expect(find.byKey(const Key('shell_nav_rail')), findsOneWidget);

      // Desktop viewport (exact 248px SidebarNav)
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      await tester.pump();
      expect(find.byKey(const Key('shell_desktop')), findsOneWidget);
      final sidebarSize =
          tester.getSize(find.byKey(const Key('shell_sidebar_nav')));
      expect(sidebarSize.width, 248);

      // Toggle theme and privacy mode
      await tester.tap(find.byKey(const Key('shell_theme_toggle')));
      await tester.pump();
      expect(controller.themeMode, ThemeMode.dark);

      await tester.tap(find.text('Visible'));
      await tester.pump();
      expect(controller.privacyMode, isTrue);

      // Switch tab via desktop sidebar
      await tester.tap(find.text('Settings'));
      await tester.pump();
      expect(controller.activeTab, KasaTab.settings);

      // Let in-flight unawaited Drift preference writes drain before closing DB.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      await tester.pump(Duration.zero);
      await tester.runAsync(() => db.close());
    });
  });
}
