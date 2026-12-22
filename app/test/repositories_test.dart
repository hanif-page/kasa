import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:kasa_app/core/cycle.dart';
import 'package:kasa_app/core/ids.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/repositories/analytics_repository.dart';
import 'package:kasa_app/data/repositories/category_repository.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';
import 'package:kasa_app/data/repositories/pocket_repository.dart';
import 'package:kasa_app/data/repositories/settings_repository.dart';
import 'package:kasa_app/data/repositories/transaction_repository.dart';

void main() {
  late AppDatabase db;
  late PocketRepository pocketRepo;
  late CategoryRepository categoryRepo;
  late TransactionRepository txRepo;
  late AnalyticsRepository analyticsRepo;
  late SettingsRepository settingsRepo;
  late String userId;

  setUp(() async {
    db = AppDatabase.inMemory();
    pocketRepo = PocketRepository(db);
    categoryRepo = CategoryRepository(db);
    txRepo = TransactionRepository(db);
    analyticsRepo = AnalyticsRepository(db);
    settingsRepo = SettingsRepository(db);
    userId = KasaIds.newId();

    await settingsRepo.upsertLocalUser(
      id: userId,
      googleSub: 'google-sub-1',
      email: 'user@example.com',
      displayName: 'Kasa User',
      baseCurrency: 'IDR',
      cycleStartDay: 1,
      pluangEnabled: false,
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Zero default categories & onboarding', () {
    test(
        'starts with zero categories and triggers onboarding until pocket, category, and first transaction exist',
        () async {
      final initialCategories =
          await categoryRepo.watchCategories(userId).first;
      expect(initialCategories, isEmpty);
      expect(await pocketRepo.watchNeedsOnboarding(userId).first, isTrue);

      final group = await pocketRepo.createGroup(userId: userId, name: 'Daily');
      final pocket = await pocketRepo.createPocket(
        userId: userId,
        groupId: group.id,
        name: 'Cash',
      );
      // Still needs onboarding because user has 0 categories.
      expect(await pocketRepo.watchNeedsOnboarding(userId).first, isTrue);

      final cat = await categoryRepo.createCategory(
        userId: userId,
        name: 'Food',
        kind: CategoryKinds.expense,
      );
      // Still needs onboarding until Step 3 (first transaction) is logged.
      expect(await pocketRepo.watchNeedsOnboarding(userId).first, isTrue);

      await txRepo.createIncomeOrExpense(
        userId: userId,
        pocketId: pocket.id,
        type: TransactionTypes.expense,
        amountMinor: 15000,
        categoryId: cat.id,
        note: 'Coffee',
      );
      expect(await pocketRepo.watchNeedsOnboarding(userId).first, isFalse);

      // Soft-deleting the last category re-enables onboarding.
      await categoryRepo.softDeleteCategory(userId: userId, categoryId: cat.id);
      expect(await pocketRepo.watchNeedsOnboarding(userId).first, isTrue);
    });
  });

  group('Pocket groups, pockets, balances, and Pluang guard', () {
    test(
        'group CRUD, reorder, and computed balances including Pluang valuation',
        () async {
      final g1 = await pocketRepo.createGroup(userId: userId, name: 'Bank');
      final g2 = await pocketRepo.createGroup(userId: userId, name: 'Invest');
      expect(g1.isDirty, isTrue);

      await pocketRepo.renameGroup(
        userId: userId,
        groupId: g1.id,
        name: 'Primary Banks',
      );
      await pocketRepo.reorderGroups(
        userId: userId,
        orderedGroupIds: [g2.id, g1.id],
      );

      final bankPocket = await pocketRepo.createPocket(
        userId: userId,
        groupId: g1.id,
        name: 'BCA',
        initialBalanceMinor: 100000,
      );
      final pluangPocket = await pocketRepo.createPocket(
        userId: userId,
        groupId: g2.id,
        name: 'Pluang US Stocks',
        pocketType: PocketTypes.investmentPluang,
        initialBalanceMinor: 500000,
      );

      final foodCat = await categoryRepo.createCategory(
        userId: userId,
        name: 'Food',
        kind: CategoryKinds.expense,
      );
      await txRepo.createIncomeOrExpense(
        userId: userId,
        pocketId: bankPocket.id,
        type: TransactionTypes.expense,
        amountMinor: 25000,
        categoryId: foodCat.id,
        note: 'Lunch',
      );

      // Before valuation exists, Pluang pocket falls back to initial + tx sum.
      var grouped = await pocketRepo.watchGroupedPockets(userId).first;
      expect(grouped.map((g) => g.group.name).toList(),
          ['Invest', 'Primary Banks']);
      expect(grouped[0].totalMinor, 500000);
      expect(grouped[1].totalMinor, 75000);

      // Insert two valuations; latest recorded_date must win.
      final now = DateTime.now().toUtc();
      await db.into(db.pocketValuations).insert(
            PocketValuationsCompanion.insert(
              id: KasaIds.newId(),
              userId: userId,
              pocketId: pluangPocket.id,
              recordedDate: '2025-05-01',
              marketValueMinor: 600000,
              updatedAt: now,
            ),
          );
      await db.into(db.pocketValuations).insert(
            PocketValuationsCompanion.insert(
              id: KasaIds.newId(),
              userId: userId,
              pocketId: pluangPocket.id,
              recordedDate: '2025-05-10',
              marketValueMinor: 750000,
              usdValueCents: const Value(4600),
              fxRateIdr: const Value(16304),
              updatedAt: now,
            ),
          );

      grouped = await pocketRepo.watchGroupedPockets(userId).first;
      expect(grouped[0].totalMinor, 750000);
      expect(grouped[0].pockets.first.latestValuation?.usdValueCents, 4600);
    });

    test('enforces Pluang read-only guard only when pluangEnabled is true',
        () async {
      final group =
          await pocketRepo.createGroup(userId: userId, name: 'Assets');
      final cash = await pocketRepo.createPocket(
        userId: userId,
        groupId: group.id,
        name: 'Cash',
      );
      final pluang = await pocketRepo.createPocket(
        userId: userId,
        groupId: group.id,
        name: 'Pluang Gold',
        pocketType: PocketTypes.investmentPluang,
      );
      final manualInv = await pocketRepo.createPocket(
        userId: userId,
        groupId: group.id,
        name: 'Bibit Manual',
        pocketType: PocketTypes.investmentManual,
      );
      final salaryCat = await categoryRepo.createCategory(
        userId: userId,
        name: 'Salary',
        kind: CategoryKinds.income,
      );

      // While disabled, full manual CRUD is permitted on Pluang pocket.
      await pocketRepo.updatePocket(
        userId: userId,
        pocketId: pluang.id,
        name: 'Pluang Gold & Stocks',
      );

      // Enable Pluang sync.
      await settingsRepo.updateUserSettings(userId, pluangEnabled: true);

      // Pluang pocket mutations must fail with PluangReadOnlyException.
      await expectLater(
        () => pocketRepo.createPocket(
          userId: userId,
          groupId: group.id,
          name: 'Manual Pluang',
          pocketType: PocketTypes.investmentPluang,
        ),
        throwsA(isA<PluangReadOnlyException>()),
      );
      await expectLater(
        () => pocketRepo.updatePocket(
          userId: userId,
          pocketId: pluang.id,
          pocketType: PocketTypes.standard,
        ),
        throwsA(isA<PluangReadOnlyException>()),
      );
      await expectLater(
        () => pocketRepo.softDeletePocket(userId: userId, pocketId: pluang.id),
        throwsA(isA<PluangReadOnlyException>()),
      );
      await expectLater(
        () => pocketRepo.softDeleteGroup(userId: userId, groupId: group.id),
        throwsA(isA<PluangReadOnlyException>()),
      );
      await expectLater(
        () => txRepo.createIncomeOrExpense(
          userId: userId,
          pocketId: pluang.id,
          type: TransactionTypes.income,
          amountMinor: 10000,
          categoryId: salaryCat.id,
        ),
        throwsA(isA<PluangReadOnlyException>()),
      );
      await expectLater(
        () => txRepo.createTransfer(
          userId: userId,
          fromPocketId: cash.id,
          toPocketId: pluang.id,
          amountMinor: 10000,
        ),
        throwsA(isA<PluangReadOnlyException>()),
      );
      await expectLater(
        () => txRepo.createTransfer(
          userId: userId,
          fromPocketId: pluang.id,
          toPocketId: cash.id,
          amountMinor: 10000,
        ),
        throwsA(isA<PluangReadOnlyException>()),
      );

      // Non-Pluang investment pocket remains editable.
      final updatedManual = await pocketRepo.updatePocket(
        userId: userId,
        pocketId: manualInv.id,
        name: 'Bibit Mutual Fund',
      );
      expect(updatedManual.name, 'Bibit Mutual Fund');
    });
  });

  group('Transactions & atomic transfers', () {
    test(
        'enforces category requirement, atomic transfer pairs, search, and delete',
        () async {
      final group = await pocketRepo.createGroup(userId: userId, name: 'Main');
      final bca = await pocketRepo.createPocket(
        userId: userId,
        groupId: group.id,
        name: 'BCA',
        initialBalanceMinor: 500000,
      );
      final gopay = await pocketRepo.createPocket(
        userId: userId,
        groupId: group.id,
        name: 'GoPay',
        initialBalanceMinor: 50000,
      );
      final food = await categoryRepo.createCategory(
        userId: userId,
        name: 'Dining',
        kind: CategoryKinds.expense,
      );
      final salary = await categoryRepo.createCategory(
        userId: userId,
        name: 'Salary',
        kind: CategoryKinds.income,
      );

      // Missing category rejected.
      await expectLater(
        () => txRepo.createIncomeOrExpense(
          userId: userId,
          pocketId: bca.id,
          type: TransactionTypes.expense,
          amountMinor: 50000,
          categoryId: null,
        ),
        throwsA(isA<CategoryRequiredException>()),
      );

      // Wrong category kind rejected.
      await expectLater(
        () => txRepo.createIncomeOrExpense(
          userId: userId,
          pocketId: bca.id,
          type: TransactionTypes.income,
          amountMinor: 50000,
          categoryId: food.id,
        ),
        throwsA(isA<ValidationException>()),
      );

      final incomeTx = await txRepo.createIncomeOrExpense(
        userId: userId,
        pocketId: bca.id,
        type: TransactionTypes.income,
        amountMinor: 1000000,
        categoryId: salary.id,
        note: 'Monthly payroll',
        occurredAt: DateTime.utc(2025, 5, 1, 9, 0),
      );
      expect(incomeTx.amountMinor, 1000000);
      expect(incomeTx.isDirty, isTrue);

      final expenseTx = await txRepo.createIncomeOrExpense(
        userId: userId,
        pocketId: gopay.id,
        type: TransactionTypes.expense,
        amountMinor: 45000,
        categoryId: food.id,
        note: 'Ramen',
        occurredAt: DateTime.utc(2025, 5, 2, 12, 0),
      );
      expect(expenseTx.amountMinor, -45000);

      // Invalid transfers rejected.
      await expectLater(
        () => txRepo.createTransfer(
          userId: userId,
          fromPocketId: bca.id,
          toPocketId: bca.id,
          amountMinor: 10000,
        ),
        throwsA(isA<TransferValidationException>()),
      );
      await expectLater(
        () => txRepo.createTransfer(
          userId: userId,
          fromPocketId: bca.id,
          toPocketId: gopay.id,
          amountMinor: 0,
        ),
        throwsA(isA<TransferValidationException>()),
      );

      // Valid atomic transfer.
      final pair = await txRepo.createTransfer(
        userId: userId,
        fromPocketId: bca.id,
        toPocketId: gopay.id,
        amountMinor: 200000,
        note: 'Top up',
        occurredAt: DateTime.utc(2025, 5, 3, 15, 0),
      );
      expect(pair.outgoing.type, TransactionTypes.transferOut);
      expect(pair.outgoing.amountMinor, -200000);
      expect(pair.outgoing.categoryId, isNull);
      expect(pair.incoming.type, TransactionTypes.transferIn);
      expect(pair.incoming.amountMinor, 200000);
      expect(pair.incoming.categoryId, isNull);
      expect(pair.outgoing.transferGroupId, pair.incoming.transferGroupId);

      // Cannot edit single leg via updateTransaction.
      await expectLater(
        () => txRepo.updateTransaction(
          userId: userId,
          transactionId: pair.outgoing.id,
          amountMinor: 300000,
        ),
        throwsA(isA<TransferValidationException>()),
      );

      // Atomic transfer update changes both legs.
      final updatedPair = await txRepo.updateTransfer(
        userId: userId,
        transferGroupId: pair.transferGroupId,
        amountMinor: 250000,
        note: 'Top up updated',
      );
      expect(updatedPair.outgoing.amountMinor, -250000);
      expect(updatedPair.incoming.amountMinor, 250000);
      expect(updatedPair.incoming.note, 'Top up updated');

      // Counterparty pocket name resolved even when filtering to one pocket.
      final bcaOnly = await txRepo
          .watchTransactions(
            userId,
            filter: TransactionFilter(pocketId: bca.id),
          )
          .first;
      final transferRow = bcaOnly.firstWhere((item) => item.isTransfer);
      expect(transferRow.counterpartyPocketName, 'GoPay');

      // Search matches category name and note case-insensitively.
      final diningSearch = await txRepo
          .watchTransactions(
            userId,
            filter: const TransactionFilter(searchQuery: 'dining'),
          )
          .first;
      expect(diningSearch.length, 1);
      expect(diningSearch.first.transaction.id, expenseTx.id);

      final noteSearch = await txRepo
          .watchTransactions(
            userId,
            filter: const TransactionFilter(searchQuery: 'PAYROLL'),
          )
          .first;
      expect(noteSearch.length, 1);
      expect(noteSearch.first.transaction.id, incomeTx.id);

      // Soft-deleting one transfer leg soft-deletes BOTH legs atomically.
      await txRepo.softDeleteTransaction(
        userId: userId,
        transactionId: pair.incoming.id,
      );
      final remaining = await txRepo.watchTransactions(userId).first;
      expect(remaining.any((item) => item.isTransfer), isFalse);
      expect(remaining.length, 2);
    });
  });

  group('Analytics strictly excludes transfers', () {
    test(
        'KPIs, cycle trend, and category breakdown exclude transfers and deletes',
        () async {
      final group = await pocketRepo.createGroup(userId: userId, name: 'All');
      final p1 = await pocketRepo.createPocket(
        userId: userId,
        groupId: group.id,
        name: 'Bank',
      );
      final p2 = await pocketRepo.createPocket(
        userId: userId,
        groupId: group.id,
        name: 'Wallet',
      );
      final salary = await categoryRepo.createCategory(
        userId: userId,
        name: 'Salary',
        kind: CategoryKinds.income,
      );
      final food = await categoryRepo.createCategory(
        userId: userId,
        name: 'Food',
        kind: CategoryKinds.expense,
        colorHex: '#FF5722',
      );
      final transport = await categoryRepo.createCategory(
        userId: userId,
        name: 'Transport',
        kind: CategoryKinds.expense,
        colorHex: '#2196F3',
      );

      // April cycle (cycleStartDay = 15): [2025-04-15, 2025-05-15)
      await txRepo.createIncomeOrExpense(
        userId: userId,
        pocketId: p1.id,
        type: TransactionTypes.income,
        amountMinor: 5000000,
        categoryId: salary.id,
        occurredAt: DateTime.utc(2025, 4, 20),
      );
      await txRepo.createIncomeOrExpense(
        userId: userId,
        pocketId: p1.id,
        type: TransactionTypes.expense,
        amountMinor: 300000,
        categoryId: food.id,
        occurredAt: DateTime.utc(2025, 4, 22),
      );
      await txRepo.createIncomeOrExpense(
        userId: userId,
        pocketId: p2.id,
        type: TransactionTypes.expense,
        amountMinor: 120000,
        categoryId: transport.id,
        occurredAt: DateTime.utc(2025, 4, 25),
      );
      // Large transfer that MUST NOT affect KPIs, trends, or breakdowns.
      await txRepo.createTransfer(
        userId: userId,
        fromPocketId: p1.id,
        toPocketId: p2.id,
        amountMinor: 2000000,
        occurredAt: DateTime.utc(2025, 4, 26),
      );

      // May cycle [2025-05-15, 2025-06-15)
      await txRepo.createIncomeOrExpense(
        userId: userId,
        pocketId: p1.id,
        type: TransactionTypes.expense,
        amountMinor: 50000,
        categoryId: food.id,
        occurredAt: DateTime.utc(2025, 5, 18),
      );
      final deletedTx = await txRepo.createIncomeOrExpense(
        userId: userId,
        pocketId: p1.id,
        type: TransactionTypes.expense,
        amountMinor: 999999,
        categoryId: food.id,
        occurredAt: DateTime.utc(2025, 5, 19),
      );
      await txRepo.softDeleteTransaction(
        userId: userId,
        transactionId: deletedTx.id,
      );

      final allKpi = await analyticsRepo.watchKpis(userId).first;
      expect(allKpi.totalIncomeMinor, 5000000);
      expect(allKpi.totalExpenseMinor, 470000);
      expect(allKpi.netCashflowMinor, 4530000);

      final aprilRange = DateRange(
        start: DateTime.utc(2025, 4, 15),
        end: DateTime.utc(2025, 5, 15),
      );
      final aprilKpi =
          await analyticsRepo.watchKpis(userId, dateRange: aprilRange).first;
      expect(aprilKpi.totalIncomeMinor, 5000000);
      expect(aprilKpi.totalExpenseMinor, 420000);
      expect(aprilKpi.netCashflowMinor, 4580000);

      final trend = await analyticsRepo
          .watchCashflowTrend(
            userId,
            cycleStartDay: 15,
            periodCount: 2,
            referenceUtc: DateTime.utc(2025, 5, 20),
          )
          .first;
      expect(trend.length, 2);
      expect(trend[0].incomeMinor, 5000000);
      expect(trend[0].expenseMinor, 420000);
      expect(trend[1].incomeMinor, 0);
      expect(trend[1].expenseMinor, 50000);

      final breakdown = await analyticsRepo
          .watchCategoryBreakdown(
            userId,
            kind: CategoryKinds.expense,
          )
          .first;
      expect(breakdown.length, 2);
      expect(breakdown[0].name, 'Food');
      expect(breakdown[0].totalMinor, 350000);
      expect(breakdown[0].colorHex, '#FF5722');
      expect(breakdown[1].name, 'Transport');
      expect(breakdown[1].totalMinor, 120000);
    });
  });

  group('Settings & SyncState', () {
    test('validates cycleStartDay, dirty flag, and all SyncState KV keys',
        () async {
      final initialUser = await settingsRepo.watchUser(userId).first;
      expect(initialUser?.isDirty, isFalse);

      await expectLater(
        () => settingsRepo.updateUserSettings(userId, cycleStartDay: 0),
        throwsA(isA<ValidationException>()),
      );
      await expectLater(
        () => settingsRepo.updateUserSettings(userId, cycleStartDay: 29),
        throwsA(isA<ValidationException>()),
      );

      final updated = await settingsRepo.updateUserSettings(
        userId,
        displayName: 'Updated Name',
        baseCurrency: 'usd',
        cycleStartDay: 25,
      );
      expect(updated.displayName, 'Updated Name');
      expect(updated.baseCurrency, 'USD');
      expect(updated.cycleStartDay, 25);
      expect(updated.isDirty, isTrue);

      await settingsRepo.setPrivacyModeEnabled(true);
      expect(await settingsRepo.getPrivacyModeEnabled(), isTrue);
      expect(await settingsRepo.watchPrivacyModeEnabled().first, isTrue);

      await settingsRepo.setWebStartPrivate(true);
      expect(await settingsRepo.getWebStartPrivate(), isTrue);

      await settingsRepo.setAppLockEnabled(true);
      expect(await settingsRepo.getAppLockEnabled(), isTrue);

      await settingsRepo.setPluangStatus('expired');
      expect(await settingsRepo.getPluangStatus(), 'expired');

      final syncTs = DateTime.utc(2025, 5, 20, 10, 0);
      await settingsRepo.setPluangLastSyncedAt(syncTs);
      expect(await settingsRepo.getPluangLastSyncedAt(), syncTs);

      await settingsRepo.setActiveUserId(userId);
      expect(await settingsRepo.getActiveUserId(), userId);

      await settingsRepo.setLastSyncedAt(userId, syncTs);
      expect(await settingsRepo.getLastSyncedAt(userId), syncTs);
      expect(
        await settingsRepo.getDateTime('last_synced_at:$userId'),
        syncTs,
      );
    });
  });
}
