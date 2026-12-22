import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:kasa_app/data/export/export_service.dart';

/// Cross-platform, dependency-free result of preparing a local export file.
///
/// Works identically across iOS, Android, Tablet, and Web with zero `dart:io`
/// or deprecated `dart:html` imports.
class ExportSaveResult {
  const ExportSaveResult({
    required this.filename,
    required this.mimeType,
    required this.byteLength,
    required this.rowCount,
    required this.isCsv,
    required this.message,
    this.csvText,
  });

  final String filename;
  final String mimeType;
  final int byteLength;
  final int rowCount;
  final bool isCsv;
  final String message;
  final String? csvText;

  /// Human-readable file size formatted using pure integer math.
  String get formattedSize {
    if (byteLength < 1024) {
      return '$byteLength B';
    }
    final wholeKb = byteLength ~/ 1024;
    final tenthsKb = ((byteLength % 1024) * 10) ~/ 1024;
    return '$wholeKb.$tenthsKb KB';
  }
}

/// Pure-Dart export helper supporting clipboard copy for CSV and safe local
/// confirmation metadata across mobile and web.
abstract final class ExportDownloadHelper {
  /// Wraps an [ExportFile] produced by [ExportService] into a UI-ready summary.
  static ExportSaveResult prepareExport(
    ExportFile file, {
    required int rowCount,
  }) {
    final isCsv = file.mimeType.startsWith('text/csv');
    final csvText =
        isCsv ? utf8.decode(file.bytes, allowMalformed: true) : null;
    final message = isCsv
        ? 'CSV generated on this device with exact integer minor units.'
        : 'Excel workbook (.xlsx) generated on this device with exact integer cells.';

    return ExportSaveResult(
      filename: file.filename,
      mimeType: file.mimeType,
      byteLength: file.bytes.length,
      rowCount: rowCount,
      isCsv: isCsv,
      message: message,
      csvText: csvText,
    );
  }

  /// Copies CSV content to the system clipboard.
  static Future<void> copyCsvToClipboard(String csvText) {
    return Clipboard.setData(ClipboardData(text: csvText));
  }
}
