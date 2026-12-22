import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:drift/drift.dart';
import 'package:excel/excel.dart';

import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/sync/sync_models.dart';

class ExportFile {
  const ExportFile({
    required this.filename,
    required this.mimeType,
    required this.bytes,
  });

  final String filename;
  final String mimeType;
  final Uint8List bytes;
}

class _ExportRowData {
  const _ExportRowData({
    required this.dateUtc,
    required this.type,
    required this.pocketName,
    required this.categoryName,
    required this.currencyCode,
    required this.amountMinor,
    required this.note,
    required this.transferGroupId,
  });

  final String dateUtc;
  final String type;
  final String pocketName;
  final String categoryName;
  final String currencyCode;
  final int amountMinor;
  final String note;
  final String transferGroupId;
}

/// Offline-only CSV and XLSX exporter reading exclusively from Drift SQLite.
///
/// Preserves exact integer minor units (`IntCellValue` in XLSX, integer string
/// in CSV) with zero floating-point conversion.
class ExportService {
  ExportService(this._db);

  final AppDatabase _db;

  static const List<String> headers = [
    'Date (UTC)',
    'Type',
    'Pocket',
    'Category',
    'Currency',
    'Amount (Minor)',
    'Note',
    'Transfer Group ID',
  ];

  static const String _csvMimeType = 'text/csv; charset=utf-8';
  static const String _xlsxMimeType =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  static const String _xlsxSheetName = 'Transactions';

  Future<ExportFile> exportCsv({
    required String userId,
    DateTime? startUtc,
    DateTime? endUtc,
    String? pocketId,
    String? type,
  }) async {
    final rows = await _loadRows(
      userId: userId,
      startUtc: startUtc,
      endUtc: endUtc,
      pocketId: pocketId,
      type: type,
    );

    final table = <List<dynamic>>[
      headers,
      ...rows.map(
        (row) => <dynamic>[
          row.dateUtc,
          row.type,
          row.pocketName,
          row.categoryName,
          row.currencyCode,
          row.amountMinor.toString(),
          row.note,
          row.transferGroupId,
        ],
      ),
    ];

    final csvString = const ListToCsvConverter().convert(table);
    final bytes = Uint8List.fromList(utf8.encode(csvString));
    return ExportFile(
      filename: _buildFilename('csv'),
      mimeType: _csvMimeType,
      bytes: bytes,
    );
  }

  Future<ExportFile> exportXlsx({
    required String userId,
    DateTime? startUtc,
    DateTime? endUtc,
    String? pocketId,
    String? type,
  }) async {
    final rows = await _loadRows(
      userId: userId,
      startUtc: startUtc,
      endUtc: endUtc,
      pocketId: pocketId,
      type: type,
    );

    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    final sheet = excel[_xlsxSheetName];
    if (defaultSheet != null && defaultSheet != _xlsxSheetName) {
      excel.delete(defaultSheet);
    }
    excel.setDefaultSheet(_xlsxSheetName);

    sheet.appendRow(headers.map<CellValue>(TextCellValue.new).toList());

    for (final row in rows) {
      sheet.appendRow(<CellValue>[
        TextCellValue(row.dateUtc),
        TextCellValue(row.type),
        TextCellValue(row.pocketName),
        TextCellValue(row.categoryName),
        TextCellValue(row.currencyCode),
        IntCellValue(row.amountMinor),
        TextCellValue(row.note),
        TextCellValue(row.transferGroupId),
      ]);
    }

    final encoded = excel.encode();
    if (encoded == null) {
      throw StateError('Failed to encode XLSX export workbook');
    }

    return ExportFile(
      filename: _buildFilename('xlsx'),
      mimeType: _xlsxMimeType,
      bytes: Uint8List.fromList(encoded),
    );
  }

  Future<List<_ExportRowData>> _loadRows({
    required String userId,
    DateTime? startUtc,
    DateTime? endUtc,
    String? pocketId,
    String? type,
  }) async {
    final query = _db.select(_db.transactions)
      ..where((t) {
        Expression<bool> predicate =
            t.userId.equals(userId) & t.deletedAt.isNull();
        if (startUtc != null) {
          predicate =
              predicate & t.occurredAt.isBiggerOrEqualValue(startUtc.toUtc());
        }
        if (endUtc != null) {
          predicate =
              predicate & t.occurredAt.isSmallerOrEqualValue(endUtc.toUtc());
        }
        if (pocketId != null) {
          predicate = predicate & t.pocketId.equals(pocketId);
        }
        if (type != null) {
          predicate = predicate & t.type.equals(type);
        }
        return predicate;
      })
      ..orderBy([
        (t) => OrderingTerm(expression: t.occurredAt, mode: OrderingMode.desc),
        (t) => OrderingTerm(expression: t.id, mode: OrderingMode.asc),
      ]);

    final transactions = await query.get();
    final pockets = await (_db.select(
      _db.pockets,
    )..where((t) => t.userId.equals(userId)))
        .get();
    final categories = await (_db.select(
      _db.categories,
    )..where((t) => t.userId.equals(userId)))
        .get();

    final pocketMap = {for (final p in pockets) p.id: p};
    final categoryMap = {for (final c in categories) c.id: c};

    return transactions.map((tx) {
      final pocket = pocketMap[tx.pocketId];
      final category =
          tx.categoryId == null ? null : categoryMap[tx.categoryId!];
      return _ExportRowData(
        dateUtc: formatUtcIso8601(tx.occurredAt),
        type: tx.type,
        pocketName: pocket?.name ?? tx.pocketId,
        categoryName: category?.name ?? '',
        currencyCode: pocket?.currencyCode ?? '',
        amountMinor: tx.amountMinor,
        note: tx.note ?? '',
        transferGroupId: tx.transferGroupId ?? '',
      );
    }).toList();
  }

  String _buildFilename(String extension) {
    final now = DateTime.now().toUtc();
    final stamp = '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    return 'kasa_transactions_$stamp.$extension';
  }
}
