import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/sync/api_client.dart';
import 'package:kasa_app/data/sync/sync_models.dart';
import 'package:kasa_app/data/sync/sync_service.dart';

http.Response _jsonResponse(Object body, {int statusCode = 200}) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: {'content-type': 'application/json'},
  );
}

void main() {
  const userId = '01900000-0000-7000-8000-000000000001';
  const otherUserId = '01900000-0000-7000-8000-000000000002';
  const groupId = '01900000-0000-7000-8000-000000000010';
  const pocketId = '01900000-0000-7000-8000-000000000020';
  const categoryId = '01900000-0000-7000-8000-000000000030';
  const txId = '01900000-0000-7000-8000-000000000040';
  const valId = '01900000-0000-7000-8000-000000000050';

  final t1 = DateTime.utc(2026, 5, 1, 10, 0, 0);
  final t2 = DateTime.utc(2026, 5, 1, 11, 0, 0);
  final t3 = DateTime.utc(2026, 5, 1, 12, 0, 0);

  Future<void> seedBaseUser(
    AppDatabase db, {
    DateTime? updatedAt,
    bool isDirty = false,
    bool pluangEnabled = false,
    String displayName = 'Hanif',
  }) async {
    await db.into(db.users).insert(
          UsersCompanion.insert(
            id: userId,
            googleSub: 'google-sub-1',
            email: 'hanif@example.com',
            displayName: displayName,
            baseCurrency: const Value('IDR'),
            cycleStartDay: const Value(25),
            pluangEnabled: Value(pluangEnabled),
            createdAt: t1,
            updatedAt: updatedAt ?? t1,
            isDirty: Value(isDirty),
          ),
        );
  }

  group('DTO JSON parity with Rust models', () {
    test(
      'TransactionDto uses JSON key "type" and integer minor units',
      () {
        final dto = TransactionDto(
          id: txId,
          pocketId: pocketId,
          txType: 'expense',
          amountMinor: 15000,
          categoryId: categoryId,
          transferGroupId: null,
          note: 'Kopi',
          occurredAt: t1,
          updatedAt: t2,
          deletedAt: null,
        );

        final json = dto.toJson();
        expect(
            json.keys,
            containsAll([
              'id',
              'pocket_id',
              'type',
              'amount_minor',
              'category_id',
              'transfer_group_id',
              'note',
              'occurred_at',
              'updated_at',
              'deleted_at',
            ]));
        expect(json.containsKey('tx_type'), isFalse);
        expect(json['type'], 'expense');
        expect(json['amount_minor'], 15000);
        expect(json['occurred_at'], '2026-05-01T10:00:00.000Z');
        expect(json['updated_at'], '2026-05-01T11:00:00.000Z');

        final roundTrip = TransactionDto.fromJson(json);
        expect(roundTrip.txType, 'expense');
        expect(roundTrip.amountMinor, 15000);
        expect(roundTrip.note, 'Kopi');
      },
    );

    test(
      'PocketValuationDto formats recorded_date as YYYY-MM-DD and integer FX',
      () {
        final dto = PocketValuationDto(
          id: valId,
          pocketId: pocketId,
          recordedDate: '2026-05-01',
          marketValueMinor: 15500000,
          usdValueCents: 95000,
          fxRateIdr: 16316,
          updatedAt: t2,
        );

        final json = dto.toJson();
        expect(
            json.keys,
            containsAll([
              'id',
              'pocket_id',
              'recorded_date',
              'market_value_minor',
              'usd_value_cents',
              'fx_rate_idr',
              'updated_at',
            ]));
        expect(json['recorded_date'], '2026-05-01');
        expect(json['market_value_minor'], 15500000);
        expect(json['usd_value_cents'], 95000);
        expect(json['fx_rate_idr'], 16316);

        final parsed = PocketValuationDto.fromJson(json);
        expect(parsed.recordedDate, '2026-05-01');
        expect(parsed.usdValueCents, 95000);

        expect(
          () => PocketValuationDto.fromJson({
            ...json,
            'recorded_date': '2026-05-01T00:00:00Z',
          }),
          throwsFormatException,
        );
      },
    );

    test('Rejects floating-point monetary fields in fromJson', () {
      expect(
        () => TransactionDto.fromJson({
          'id': txId,
          'pocket_id': pocketId,
          'type': 'expense',
          'amount_minor': 15000.5,
          'category_id': categoryId,
          'transfer_group_id': null,
          'note': null,
          'occurred_at': t1.toIso8601String(),
          'updated_at': t2.toIso8601String(),
          'deleted_at': null,
        }),
        throwsFormatException,
      );
    });

    test('Auth and Pluang DTOs round-trip exact snake_case keys', () {
      final authJson = {
        'access_token': 'tok_123',
        'user_id': userId,
        'email': 'hanif@example.com',
        'display_name': 'Hanif',
        'base_currency': 'IDR',
        'cycle_start_day': 25,
        'pluang_enabled': false,
      };
      expect(AuthResponseDto.fromJson(authJson).toJson(), authJson);

      final statusJson = {
        'enabled': true,
        'status': 'expired',
        'last_synced_at': '2026-05-01T10:00:00.000Z',
        'cached_valuations_count': 42,
      };
      expect(PluangStatusDto.fromJson(statusJson).toJson(), statusJson);

      final connectJson = {
        'authorization_url': 'https://pluang.example/oauth/authorize',
        'state': 'abc',
      };
      expect(PluangConnectDto.fromJson(connectJson).toJson(), connectJson);

      final syncJson = {
        'status': 'connected',
        'synced_pockets': 2,
        'synced_valuations': 10,
        'last_synced_at': '2026-05-01T12:00:00.000Z',
      };
      expect(PluangSyncResponseDto.fromJson(syncJson).toJson(), syncJson);
    });
  });

  group('KasaApiClient', () {
    test('Sends Authorization header, query params, and parses API errors',
        () async {
      final seenRequests = <http.Request>[];
      final mockClient = MockClient((req) async {
        seenRequests.add(req);
        if (req.url.path == '/api/v1/auth/dev') {
          return _jsonResponse({
            'access_token': 'jwt-dev-token',
            'user_id': userId,
            'email': 'dev@example.com',
            'display_name': 'Dev',
            'base_currency': 'IDR',
            'cycle_start_day': 1,
            'pluang_enabled': false,
          });
        }
        if (req.url.path == '/api/v1/sync/pull') {
          return _jsonResponse({
            'synced_at': t2.toIso8601String(),
            'user_settings': null,
            'pocket_groups': [],
            'pockets': [],
            'categories': [],
            'transactions': [],
            'pocket_valuations': [],
          });
        }
        return _jsonResponse(
          {
            'error': {
              'code': 'unauthorized',
              'message': 'Missing or invalid token',
            },
          },
          statusCode: 401,
        );
      });

      final api = KasaApiClient(
        baseUrl: 'https://api.kasa.test/',
        tokenProvider: () async => 'secret-jwt',
        httpClient: mockClient,
      );

      final auth = await api.authWithDev(email: 'dev@example.com');
      expect(auth.userId, userId);
      expect(seenRequests.first.headers['Authorization'], isNull);

      final pull = await api.pullSync(since: t1);
      expect(pull.syncedAt, t2);
      expect(
        seenRequests[1].headers['Authorization'],
        'Bearer secret-jwt',
      );
      expect(
        seenRequests[1].url.queryParameters['since'],
        formatUtcIso8601(t1),
      );

      await expectLater(
        () => api.getPluangStatus(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.code, 'code', 'unauthorized')
              .having((e) => e.message, 'message', 'Missing or invalid token'),
        ),
      );
    });
  });

  group('SyncService', () {
    late AppDatabase db;

    setUp(() {
      db = AppDatabase.inMemory();
    });

    tearDown(() async {
      await db.close();
    });

    test('Pushes all dirty rows and clears isDirty on success', () async {
      await seedBaseUser(db, updatedAt: t1, isDirty: true);
      await db.into(db.pocketGroups).insert(
            PocketGroupsCompanion.insert(
              id: groupId,
              userId: userId,
              name: 'Daily',
              updatedAt: t1,
              isDirty: const Value(true),
            ),
          );
      await db.into(db.pockets).insert(
            PocketsCompanion.insert(
              id: pocketId,
              userId: userId,
              groupId: groupId,
              name: 'Cash',
              pocketType: const Value('standard'),
              initialBalanceMinor: const Value(500000),
              updatedAt: t1,
              isDirty: const Value(true),
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              id: categoryId,
              userId: userId,
              name: 'Coffee',
              kind: 'expense',
              updatedAt: t1,
              isDirty: const Value(true),
            ),
          );
      await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              id: txId,
              userId: userId,
              pocketId: pocketId,
              type: 'expense',
              amountMinor: 25000,
              categoryId: const Value(categoryId),
              occurredAt: t1,
              updatedAt: t1,
              isDirty: const Value(true),
            ),
          );
      await db.into(db.pocketValuations).insert(
            PocketValuationsCompanion.insert(
              id: valId,
              userId: userId,
              pocketId: pocketId,
              recordedDate: '2026-05-01',
              marketValueMinor: 475000,
              updatedAt: t1,
              isDirty: const Value(true),
            ),
          );

      Map<String, dynamic>? pushedPayload;
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/sync/push') {
          pushedPayload = jsonDecode(req.body) as Map<String, dynamic>;
          return _jsonResponse({
            'synced_at': t2.toIso8601String(),
            'applied_count': 6,
          });
        }
        if (req.url.path == '/api/v1/sync/pull') {
          return _jsonResponse({
            'synced_at': t2.toIso8601String(),
            'user_settings': null,
            'pocket_groups': [],
            'pockets': [],
            'categories': [],
            'transactions': [],
            'pocket_valuations': [],
          });
        }
        return _jsonResponse({}, statusCode: 404);
      });

      final service = SyncService(
        db: db,
        apiClient: KasaApiClient(
          baseUrl: 'https://api.kasa.test',
          httpClient: client,
        ),
      );
      addTearDown(service.dispose);

      final result = await service.syncNow(userId: userId);
      expect(result.status, SyncStatus.synced);
      expect(result.pushedCount, 6);
      expect(result.pulledCount, 0);
      expect(result.syncedAt, t2);
      expect(service.currentStatus, SyncStatus.synced);

      expect(pushedPayload, isNotNull);
      final txList = pushedPayload!['transactions'] as List<dynamic>;
      expect((txList.single as Map<String, dynamic>)['type'], 'expense');
      final valList = pushedPayload!['pocket_valuations'] as List<dynamic>;
      expect(
        (valList.single as Map<String, dynamic>)['recorded_date'],
        '2026-05-01',
      );

      expect(
        (await (db.select(db.users)..where((t) => t.id.equals(userId)))
                .getSingle())
            .isDirty,
        isFalse,
      );
      expect(
        (await (db.select(db.transactions)..where((t) => t.id.equals(txId)))
                .getSingle())
            .isDirty,
        isFalse,
      );
      expect(
        (await (db.select(db.pocketValuations)
                  ..where((t) => t.id.equals(valId)))
                .getSingle())
            .isDirty,
        isFalse,
      );

      final cursor = await (db.select(db.syncState)
            ..where((t) => t.key.equals(SyncService.syncCursorKey(userId))))
          .getSingle();
      expect(cursor.value, formatUtcIso8601(t2));
    });

    test(
      'Concurrent local edit during push flight keeps row isDirty = true',
      () async {
        await seedBaseUser(db);
        await db.into(db.pocketGroups).insert(
              PocketGroupsCompanion.insert(
                id: groupId,
                userId: userId,
                name: 'Original',
                updatedAt: t1,
                isDirty: const Value(true),
              ),
            );

        final client = MockClient((req) async {
          if (req.url.path == '/api/v1/sync/push') {
            // Simulate user editing the row while the push request is in flight.
            await (db.update(db.pocketGroups)
                  ..where((t) => t.id.equals(groupId)))
                .write(
              PocketGroupsCompanion(
                name: const Value('Edited In Flight'),
                updatedAt: Value(t2),
                isDirty: const Value(true),
              ),
            );
            return _jsonResponse({
              'synced_at': t2.toIso8601String(),
              'applied_count': 1,
            });
          }
          return _jsonResponse({
            'synced_at': t2.toIso8601String(),
            'user_settings': null,
            'pocket_groups': [],
            'pockets': [],
            'categories': [],
            'transactions': [],
            'pocket_valuations': [],
          });
        });

        final service = SyncService(
          db: db,
          apiClient: KasaApiClient(
            baseUrl: 'https://api.kasa.test',
            httpClient: client,
          ),
        );
        addTearDown(service.dispose);

        final result = await service.syncNow(userId: userId);
        expect(result.status, SyncStatus.synced);

        final row = await (db.select(
          db.pocketGroups,
        )..where((t) => t.id.equals(groupId)))
            .getSingle();
        expect(row.name, 'Edited In Flight');
        expect(row.isDirty, isTrue);
      },
    );

    test(
      'Pull applies LWW (newer wins, older ignored, equal dirty kept) and soft deletes',
      () async {
        await seedBaseUser(
          db,
          updatedAt: t2,
          isDirty: true,
          pluangEnabled: false,
          displayName: 'Local Newer Name',
        );
        await db.into(db.pocketGroups).insert(
              PocketGroupsCompanion.insert(
                id: groupId,
                userId: userId,
                name: 'Local Newer Group',
                updatedAt: t3,
                isDirty: const Value(false),
              ),
            );
        await db.into(db.pockets).insert(
              PocketsCompanion.insert(
                id: pocketId,
                userId: userId,
                groupId: groupId,
                name: 'Local Dirty Tie Pocket',
                pocketType: const Value('standard'),
                updatedAt: t2,
                isDirty: const Value(false),
              ),
            );
        await db.into(db.categories).insert(
              CategoriesCompanion.insert(
                id: categoryId,
                userId: userId,
                name: 'Old Category',
                kind: 'expense',
                updatedAt: t1,
                isDirty: const Value(true),
              ),
            );
        await db.into(db.transactions).insert(
              TransactionsCompanion.insert(
                id: txId,
                userId: userId,
                pocketId: pocketId,
                type: 'expense',
                amountMinor: 10000,
                occurredAt: t1,
                updatedAt: t1,
                isDirty: const Value(false),
              ),
            );

        final client = MockClient((req) async {
          if (req.url.path == '/api/v1/sync/push') {
            // Mark pocket dirty with timestamp t2 during push flight so it is
            // NOT in the pushed snapshot and remains dirty for the tie check.
            await (db.update(db.pockets)..where((t) => t.id.equals(pocketId)))
                .write(const PocketsCompanion(isDirty: Value(true)));
            return _jsonResponse({
              'synced_at': t3.toIso8601String(),
              'applied_count': 1,
            });
          }
          return _jsonResponse({
            'synced_at': t3.toIso8601String(),
            'user_settings': {
              'display_name': 'Remote Older Name',
              'base_currency': 'IDR',
              'cycle_start_day': 1,
              'pluang_enabled': true,
              'updated_at': t1.toIso8601String(),
            },
            'pocket_groups': [
              {
                'id': groupId,
                'name': 'Remote Older Group',
                'sort_order': 0,
                'updated_at': t2.toIso8601String(),
                'deleted_at': null,
              },
            ],
            'pockets': [
              {
                'id': pocketId,
                'group_id': groupId,
                'name': 'Remote Tie Pocket',
                'currency_code': 'IDR',
                'pocket_type': 'standard',
                'initial_balance_minor': 0,
                'updated_at': t2.toIso8601String(),
                'deleted_at': null,
              },
            ],
            'categories': [
              {
                'id': categoryId,
                'name': 'Remote Newer Category',
                'kind': 'expense',
                'icon': null,
                'color_hex': null,
                'sort_order': 1,
                'updated_at': t3.toIso8601String(),
                'deleted_at': null,
              },
            ],
            'transactions': [
              {
                'id': txId,
                'pocket_id': pocketId,
                'type': 'expense',
                'amount_minor': 10000,
                'category_id': categoryId,
                'transfer_group_id': null,
                'note': 'Deleted remotely',
                'occurred_at': t1.toIso8601String(),
                'updated_at': t3.toIso8601String(),
                'deleted_at': t3.toIso8601String(),
              },
            ],
            'pocket_valuations': [],
          });
        });

        final service = SyncService(
          db: db,
          apiClient: KasaApiClient(
            baseUrl: 'https://api.kasa.test',
            httpClient: client,
          ),
        );
        addTearDown(service.dispose);

        // First mark user & group as non-dirty to focus assertions on LWW pull behavior
        await (db.update(db.users)..where((t) => t.id.equals(userId)))
            .write(const UsersCompanion(isDirty: Value(false)));
        await (db.update(db.pocketGroups)..where((t) => t.id.equals(groupId)))
            .write(const PocketGroupsCompanion(isDirty: Value(false)));

        final result = await service.syncNow(userId: userId);
        expect(result.status, SyncStatus.synced);

        // User keeps newer local display_name, yet mirrors server pluang_enabled.
        final user = await (db.select(db.users)
              ..where((t) => t.id.equals(userId)))
            .getSingle();
        expect(user.displayName, 'Local Newer Name');
        expect(user.pluangEnabled, isTrue);

        // Older remote group is ignored.
        final group = await (db.select(
          db.pocketGroups,
        )..where((t) => t.id.equals(groupId)))
            .getSingle();
        expect(group.name, 'Local Newer Group');

        // Equal-timestamp dirty local pocket is preserved.
        final pocket = await (db.select(
          db.pockets,
        )..where((t) => t.id.equals(pocketId)))
            .getSingle();
        expect(pocket.name, 'Local Dirty Tie Pocket');
        expect(pocket.isDirty, isTrue);

        // Newer remote category wins.
        final category = await (db.select(
          db.categories,
        )..where((t) => t.id.equals(categoryId)))
            .getSingle();
        expect(category.name, 'Remote Newer Category');
        expect(category.isDirty, isFalse);

        // Soft delete propagates.
        final tx = await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(txId)))
            .getSingle();
        expect(tx.deletedAt, t3);
        expect(tx.isDirty, isFalse);
      },
    );

    test(
      'SocketException and ClientException set SyncStatus.offline and preserve dirty rows',
      () async {
        await seedBaseUser(db);
        await db.into(db.pocketGroups).insert(
              PocketGroupsCompanion.insert(
                id: groupId,
                userId: userId,
                name: 'Offline Draft',
                updatedAt: t1,
                isDirty: const Value(true),
              ),
            );

        for (final error in <Object>[
          const SocketException('Failed host lookup'),
          http.ClientException('Connection reset'),
          TimeoutException('Request timed out'),
        ]) {
          final client = MockClient((_) async => throw error);
          final service = SyncService(
            db: db,
            apiClient: KasaApiClient(
              baseUrl: 'https://api.kasa.test',
              httpClient: client,
            ),
          );
          final statuses = <SyncStatus>[];
          final sub = service.statusStream.listen(statuses.add);

          final result = await service.syncNow(userId: userId);
          await Future<void>.delayed(Duration.zero);

          expect(result.status, SyncStatus.offline);
          expect(service.currentStatus, SyncStatus.offline);
          expect(statuses, contains(SyncStatus.offline));

          final group = await (db.select(
            db.pocketGroups,
          )..where((t) => t.id.equals(groupId)))
              .getSingle();
          expect(group.isDirty, isTrue);

          await sub.cancel();
          service.dispose();
        }
      },
    );

    test('Ignores dirty rows belonging to other users', () async {
      await seedBaseUser(db);
      await db.into(db.users).insert(
            UsersCompanion.insert(
              id: otherUserId,
              googleSub: 'google-sub-2',
              email: 'other@example.com',
              displayName: 'Other',
              createdAt: t1,
              updatedAt: t1,
            ),
          );
      await db.into(db.pocketGroups).insert(
            PocketGroupsCompanion.insert(
              id: '01900000-0000-7000-8000-000000000099',
              userId: otherUserId,
              name: 'Other User Group',
              updatedAt: t1,
              isDirty: const Value(true),
            ),
          );

      var pushCalled = false;
      final client = MockClient((req) async {
        if (req.url.path == '/api/v1/sync/push') {
          pushCalled = true;
        }
        return _jsonResponse({
          'synced_at': t2.toIso8601String(),
          'user_settings': null,
          'pocket_groups': [],
          'pockets': [],
          'categories': [],
          'transactions': [],
          'pocket_valuations': [],
        });
      });

      final service = SyncService(
        db: db,
        apiClient: KasaApiClient(
          baseUrl: 'https://api.kasa.test',
          httpClient: client,
        ),
      );
      addTearDown(service.dispose);

      final result = await service.syncNow(userId: userId);
      expect(result.status, SyncStatus.synced);
      expect(pushCalled, isFalse);
    });

    test('HTTP ApiException sets SyncStatus.error and preserves dirty rows',
        () async {
      await seedBaseUser(db);
      await db.into(db.pocketGroups).insert(
            PocketGroupsCompanion.insert(
              id: groupId,
              userId: userId,
              name: 'Pending',
              updatedAt: t1,
              isDirty: const Value(true),
            ),
          );

      final client = MockClient(
        (_) async => _jsonResponse(
          {
            'error': {
              'code': 'unauthorized',
              'message': 'Token expired',
            },
          },
          statusCode: 401,
        ),
      );
      final service = SyncService(
        db: db,
        apiClient: KasaApiClient(
          baseUrl: 'https://api.kasa.test',
          httpClient: client,
        ),
      );
      addTearDown(service.dispose);

      final result = await service.syncNow(userId: userId);
      expect(result.status, SyncStatus.error);
      expect(result.errorMessage, 'unauthorized: Token expired');
      expect(service.currentStatus, SyncStatus.error);

      final group = await (db.select(
        db.pocketGroups,
      )..where((t) => t.id.equals(groupId)))
          .getSingle();
      expect(group.isDirty, isTrue);
    });
  });
}
