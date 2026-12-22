import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/export/export_service.dart';

void main() {
  const userId = '01900000-0000-7000-8000-000000000001';
  const groupId = '01900000-0000-7000-8000-000000000010';
  const bankPocketId = '01900000-0000-7000-8000-000000000020';
  const cashPocketId = '01900000-0000-7000-8000-000000000021';
  const foodCategoryId = '01900000-0000-7000-8000-000000000030';
  const transferGroupId = '01900000-0000-7000-8000-000000000088';

  final t1 = DateTime.utc(2026, 5, 1, 8, 0, 0);
  final t2 = DateTime.utc(2026, 5, 2, 9, 30, 0);
  final t3 = DateTime.utc(2026, 5, 3, 12, 0, 0);

  late AppDatabase db;
  late ExportService exportService;

  setUp(() async {
    db = AppDatabase.inMemory();
    exportService = ExportService(db);

    await db.into(db.users).insert(
          UsersCompanion.insert(
            id: userId,
            googleSub: 'google-sub-export',
            email: 'export@example.com',
            displayName: 'Exporter',
            createdAt: t1,
            updatedAt: t1,
          ),
        );
    await db.into(db.pocketGroups).insert(
          PocketGroupsCompanion.insert(
            id: groupId,
            userId: userId,
            name: 'Accounts',
            updatedAt: t1,
          ),
        );
    await db.into(db.pockets).insert(
          PocketsCompanion.insert(
            id: bankPocketId,
            userId: userId,
            groupId: groupId,
            name: 'BCA Main',
            currencyCode: const Value('IDR'),
            pocketType: const Value('standard'),
            updatedAt: t1,
          ),
        );
    await db.into(db.pockets).insert(
          PocketsCompanion.insert(
            id: cashPocketId,
            userId: userId,
            groupId: groupId,
            name: 'Wallet',
            currencyCode: const Value('IDR'),
            pocketType: const Value('standard'),
            updatedAt: t1,
          ),
        );
    await db.into(db.categories).insert(
          CategoriesCompanion.insert(
            id: foodCategoryId,
            userId: userId,
            name: 'Food & Coffee',
            kind: 'expense',
            updatedAt: t1,
          ),
        );

    // 1. Standard expense (IDR -15000)
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            id: '01900000-0000-7000-8000-000000000101',
            userId: userId,
            pocketId: cashPocketId,
            type: 'expense',
            amountMinor: -15000,
            categoryId: const Value(foodCategoryId),
            note: const Value('Es kopi, "less sugar"'),
            occurredAt: t1,
            updatedAt: t1,
          ),
        );

    // 2. Paired transfer legs
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            id: '01900000-0000-7000-8000-000000000102',
            userId: userId,
            pocketId: bankPocketId,
            type: 'transfer_out',
            amountMinor: -500000,
            transferGroupId: const Value(transferGroupId),
            note: const Value('ATM withdrawal'),
            occurredAt: t2,
            updatedAt: t2,
          ),
        );
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            id: '01900000-0000-7000-8000-000000000103',
            userId: userId,
            pocketId: cashPocketId,
            type: 'transfer_in',
            amountMinor: 500000,
            transferGroupId: const Value(transferGroupId),
            note: const Value('ATM withdrawal'),
            occurredAt: t2,
            updatedAt: t2,
          ),
        );

    // 3. Soft-deleted transaction (must be excluded)
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            id: '01900000-0000-7000-8000-000000000104',
            userId: userId,
            pocketId: bankPocketId,
            type: 'expense',
            amountMinor: -999999,
            note: const Value('Deleted row'),
            occurredAt: t3,
            updatedAt: t3,
            deletedAt: Value(t3),
          ),
        );
  });

  tearDown(() async {
    await db.close();
  });

  test(
      'exportCsv outputs exact headers, integer amounts, transfers, and excludes soft deletes',
      () async {
    final file = await exportService.exportCsv(userId: userId);
    expect(file.filename, endsWith('.csv'));
    expect(file.mimeType, startsWith('text/csv'));

    final content = utf8.decode(file.bytes);
    final rows =
        const CsvToListConverter(shouldParseNumbers: false).convert(content);

    expect(rows.first, ExportService.headers);
    // Header + 3 active rows (deleted row excluded).
    expect(rows.length, 4);

    // Latest first (t2 transfer_out, t2 transfer_in, t1 expense).
    expect(rows[1][1], 'transfer_out');
    expect(rows[1][2], 'BCA Main');
    expect(rows[1][4], 'IDR');
    expect(rows[1][5], '-500000');
    expect(rows[1][7], transferGroupId);

    expect(rows[2][1], 'transfer_in');
    expect(rows[2][2], 'Wallet');
    expect(rows[2][5], '500000');
    expect(rows[2][7], transferGroupId);

    expect(rows[3][1], 'expense');
    expect(rows[3][2], 'Wallet');
    expect(rows[3][3], 'Food & Coffee');
    expect(rows[3][5], '-15000');
    expect(rows[3][6], 'Es kopi, "less sugar"');
    expect(rows[3][7], '');

    expect(content, isNot(contains('Deleted row')));
  });

  test('exportXlsx round-trips via Excel.decodeBytes with IntCellValue amounts',
      () async {
    final file = await exportService.exportXlsx(userId: userId);
    expect(file.filename, endsWith('.xlsx'));
    expect(
      file.mimeType,
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );

    final decoded = Excel.decodeBytes(file.bytes);
    final sheetName = decoded.getDefaultSheet();
    expect(sheetName, 'Transactions');
    final sheet = decoded.tables[sheetName]!;

    expect(sheet.maxRows, 4);
    expect(
      sheet.row(0).map((cell) => cell?.value.toString()).toList(),
      ExportService.headers,
    );

    final transferOutAmount = sheet.row(1)[5]?.value;
    expect(transferOutAmount, isA<IntCellValue>());
    expect((transferOutAmount! as IntCellValue).value, -500000);

    final transferInAmount = sheet.row(2)[5]?.value;
    expect(transferInAmount, isA<IntCellValue>());
    expect((transferInAmount! as IntCellValue).value, 500000);

    final expenseAmount = sheet.row(3)[5]?.value;
    expect(expenseAmount, isA<IntCellValue>());
    expect((expenseAmount! as IntCellValue).value, -15000);
    expect(sheet.row(3)[3]?.value.toString(), 'Food & Coffee');
  });

  test('Filters by pocketId, type, and date range', () async {
    final filtered = await exportService.exportCsv(
      userId: userId,
      pocketId: cashPocketId,
      type: 'expense',
      startUtc: t1,
      endUtc: t1,
    );
    final rows = const CsvToListConverter(shouldParseNumbers: false)
        .convert(utf8.decode(filtered.bytes));
    expect(rows.length, 2);
    expect(rows[1][5], '-15000');
  });
}
