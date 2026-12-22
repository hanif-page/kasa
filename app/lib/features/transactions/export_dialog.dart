import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/core/cycle.dart';
import 'package:kasa_app/data/export/export_service.dart';
import 'package:kasa_app/data/repositories/transaction_repository.dart';
import 'package:kasa_app/data/sync/sync_models.dart';
import 'package:kasa_app/features/transactions/download_helper.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

/// Opens the offline CSV / Excel (`.xlsx`) export dialog.
///
/// Reads exclusively from on-device Drift SQLite — zero network requests.
Future<void> showExportDialog(
  BuildContext context, {
  TransactionFilter? activeFilter,
  String? activePocketName,
  bool transfersOnly = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _ExportDialog(
      activeFilter: activeFilter,
      activePocketName: activePocketName,
      transfersOnly: transfersOnly,
    ),
  );
}

enum _ExportScope { currentView, allTime }

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({
    this.activeFilter,
    this.activePocketName,
    this.transfersOnly = false,
  });

  final TransactionFilter? activeFilter;
  final String? activePocketName;
  final bool transfersOnly;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  _ExportScope _scope = _ExportScope.currentView;
  bool _isExporting = false;
  bool _copied = false;
  String? _errorMessage;
  ExportSaveResult? _result;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final controller = KasaScope.of(context);
    final activeRange =
        widget.activeFilter?.dateRange ?? controller.activeDateRange();
    final pocketId = _scope == _ExportScope.currentView
        ? widget.activeFilter?.pocketId
        : null;
    final txType =
        _scope == _ExportScope.currentView ? widget.activeFilter?.type : null;
    final scopeRange = _scope == _ExportScope.currentView ? activeRange : null;

    return Dialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: colors.bgAccent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.download_rounded,
                      color: colors.brandAccent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Export transactions',
                          style: KasaTypography.sectionTitle.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Export on this device — No sync required.',
                          style: KasaTypography.timestamp.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SegmentedSwitch<_ExportScope>(
                options: const [
                  SegmentedOption(
                    value: _ExportScope.currentView,
                    label: 'Current View',
                  ),
                  SegmentedOption(
                    value: _ExportScope.allTime,
                    label: 'All-Time',
                  ),
                ],
                selected: _scope,
                onChanged: (next) {
                  setState(() {
                    _scope = next;
                    _result = null;
                    _errorMessage = null;
                    _copied = false;
                  });
                },
              ),
              const SizedBox(height: 16),
              KasaCard(
                color: colors.surfaceSubtle,
                borderColor: colors.border,
                padding: const EdgeInsets.all(14),
                radius: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.storage_rounded,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _describeScope(
                              controller.timeframePreset,
                              scopeRange,
                              pocketId,
                              txType,
                            ),
                            style: KasaTypography.tabular(
                              KasaTypography.timestamp.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Amounts use exact integer minor units (whole Rupiah for IDR). Soft-deleted rows are excluded.',
                      style: KasaTypography.timestamp.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          _isExporting ? null : () => _runExport(isCsv: true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.textPrimary,
                        side: BorderSide(color: colors.border),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.description_outlined, size: 18),
                      label: const Text('Export CSV'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed:
                          _isExporting ? null : () => _runExport(isCsv: false),
                      style: FilledButton.styleFrom(
                        backgroundColor: colors.brandPrimary,
                        foregroundColor: colors.brandOnPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.table_chart_outlined, size: 18),
                      label: const Text('Export Excel'),
                    ),
                  ),
                ],
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.bgWarning,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.warning),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: colors.textWarning,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: KasaTypography.timestamp.copyWith(
                            color: colors.textWarning,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: 16),
                _ExportResultCard(
                  result: _result!,
                  copied: _copied,
                  onCopyCsv: _result!.csvText == null
                      ? null
                      : () => _copyCsv(_result!.csvText!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _describeScope(
    TimeframePreset preset,
    DateRange? range,
    String? pocketId,
    String? txType,
  ) {
    final parts = <String>[];
    if (_scope == _ExportScope.allTime || preset == TimeframePreset.allTime) {
      parts.add('All-Time');
    } else if (range != null) {
      final fmt = DateFormat('d MMM yyyy');
      final inclusiveEnd = range.end.subtract(const Duration(days: 1));
      parts.add(
        '${fmt.format(range.start.toLocal())} – ${fmt.format(inclusiveEnd.toLocal())}',
      );
    }

    if (pocketId != null) {
      parts.add(
        widget.activePocketName != null && widget.activePocketName!.isNotEmpty
            ? 'Pocket: ${widget.activePocketName}'
            : 'Filtered pocket',
      );
    }
    if (widget.transfersOnly && _scope == _ExportScope.currentView) {
      parts.add('Type: Transfer');
    } else if (txType != null) {
      parts.add('Type: ${_formatTypeLabel(txType)}');
    }
    return parts.join(' · ');
  }

  String _formatTypeLabel(String type) {
    switch (type) {
      case TransactionTypes.income:
        return 'Income';
      case TransactionTypes.expense:
        return 'Expense';
      case TransactionTypes.transferIn:
        return 'Transfer In';
      case TransactionTypes.transferOut:
        return 'Transfer Out';
      default:
        return type;
    }
  }

  Future<void> _runExport({required bool isCsv}) async {
    final controller = KasaScope.read(context);
    final userId = controller.userId;
    if (userId == null) {
      setState(() {
        _errorMessage = 'Sign in before exporting transactions.';
      });
      return;
    }

    setState(() {
      _isExporting = true;
      _errorMessage = null;
      _copied = false;
    });

    try {
      final useCurrent = _scope == _ExportScope.currentView;
      final range = useCurrent
          ? (widget.activeFilter?.dateRange ?? controller.activeDateRange())
          : null;
      final isAllTimePreset =
          !useCurrent || controller.timeframePreset == TimeframePreset.allTime;
      final startUtc = isAllTimePreset ? null : range?.start.toUtc();
      // DateRange is half-open [start, end), while ExportService uses <= endUtc.
      final endUtc = (isAllTimePreset || range == null)
          ? null
          : range.end.toUtc().subtract(const Duration(milliseconds: 1));
      final pocketId = useCurrent ? widget.activeFilter?.pocketId : null;
      final filterTransfersOnly = useCurrent && widget.transfersOnly;
      final txType = (useCurrent && !filterTransfersOnly)
          ? widget.activeFilter?.type
          : null;

      final loadedMatching = await controller.transactions
          .watchTransactions(
            userId,
            filter: TransactionFilter(
              pocketId: pocketId,
              type: txType,
              dateRange: isAllTimePreset ? null : range,
            ),
          )
          .first;

      final matching = filterTransfersOnly
          ? loadedMatching.where((item) => item.isTransfer).toList()
          : loadedMatching;

      final ExportFile file;
      if (filterTransfersOnly) {
        file = _buildFilteredExportFile(matching, isCsv: isCsv);
      } else {
        file = isCsv
            ? await controller.exportService.exportCsv(
                userId: userId,
                startUtc: startUtc,
                endUtc: endUtc,
                pocketId: pocketId,
                type: txType,
              )
            : await controller.exportService.exportXlsx(
                userId: userId,
                startUtc: startUtc,
                endUtc: endUtc,
                pocketId: pocketId,
                type: txType,
              );
      }

      final result = ExportDownloadHelper.prepareExport(
        file,
        rowCount: matching.length,
      );

      if (!mounted) {
        return;
      }
      setState(() {
        _result = result;
        _isExporting = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = 'Export failed: $error';
        _isExporting = false;
      });
    }
  }

  ExportFile _buildFilteredExportFile(
    List<TransactionListItem> items, {
    required bool isCsv,
  }) {
    final sorted = List<TransactionListItem>.from(items)
      ..sort((a, b) {
        final dateCmp =
            b.transaction.occurredAt.compareTo(a.transaction.occurredAt);
        if (dateCmp != 0) {
          return dateCmp;
        }
        return a.transaction.id.compareTo(b.transaction.id);
      });

    final now = DateTime.now().toUtc();
    final stamp = '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';

    if (isCsv) {
      final table = <List<dynamic>>[
        ExportService.headers,
        ...sorted.map(
          (item) => <dynamic>[
            formatUtcIso8601(item.transaction.occurredAt),
            item.transaction.type,
            item.pocketName,
            item.category?.name ?? '',
            item.currencyCode,
            item.transaction.amountMinor.toString(),
            item.transaction.note ?? '',
            item.transaction.transferGroupId ?? '',
          ],
        ),
      ];
      final csvString = const ListToCsvConverter().convert(table);
      return ExportFile(
        filename: 'kasa_transactions_$stamp.csv',
        mimeType: 'text/csv; charset=utf-8',
        bytes: Uint8List.fromList(utf8.encode(csvString)),
      );
    }

    const sheetName = 'Transactions';
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    final sheet = excel[sheetName];
    if (defaultSheet != null && defaultSheet != sheetName) {
      excel.delete(defaultSheet);
    }
    excel.setDefaultSheet(sheetName);
    sheet.appendRow(
      ExportService.headers.map<CellValue>(TextCellValue.new).toList(),
    );
    for (final item in sorted) {
      sheet.appendRow(<CellValue>[
        TextCellValue(formatUtcIso8601(item.transaction.occurredAt)),
        TextCellValue(item.transaction.type),
        TextCellValue(item.pocketName),
        TextCellValue(item.category?.name ?? ''),
        TextCellValue(item.currencyCode),
        IntCellValue(item.transaction.amountMinor),
        TextCellValue(item.transaction.note ?? ''),
        TextCellValue(item.transaction.transferGroupId ?? ''),
      ]);
    }
    final encoded = excel.encode();
    if (encoded == null) {
      throw StateError('Failed to encode XLSX export workbook');
    }
    return ExportFile(
      filename: 'kasa_transactions_$stamp.xlsx',
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      bytes: Uint8List.fromList(encoded),
    );
  }

  Future<void> _copyCsv(String csvText) async {
    try {
      await ExportDownloadHelper.copyCsvToClipboard(csvText);
      if (!mounted) {
        return;
      }
      setState(() {
        _copied = true;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = 'Could not copy CSV: $error';
      });
    }
  }
}

class _ExportResultCard extends StatelessWidget {
  const _ExportResultCard({
    required this.result,
    required this.copied,
    this.onCopyCsv,
  });

  final ExportSaveResult result;
  final bool copied;
  final VoidCallback? onCopyCsv;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final previewLines = result.csvText
        ?.split('\n')
        .where((line) => line.trim().isNotEmpty)
        .take(8)
        .join('\n');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.bgAccent,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.brandAccent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: colors.income,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  result.filename,
                  style: KasaTypography.rowTitle.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${result.rowCount} ${result.rowCount == 1 ? 'row' : 'rows'} · ${result.formattedSize} · Local SQLite',
            style: KasaTypography.tabular(
              KasaTypography.timestamp.copyWith(
                color: colors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            result.message,
            style: KasaTypography.timestamp.copyWith(
              color: colors.textSecondary,
            ),
          ),
          if (previewLines != null && previewLines.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              constraints: const BoxConstraints(maxHeight: 120),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: colors.border),
              ),
              child: SingleChildScrollView(
                child: Text(
                  previewLines,
                  style: KasaTypography.tabular(
                    KasaTypography.timestamp.copyWith(
                      color: colors.textPrimary,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (onCopyCsv != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: onCopyCsv,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.textPrimary,
                  backgroundColor: colors.surface,
                  side: BorderSide(color: colors.border),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                icon: Icon(
                  copied ? Icons.check_rounded : Icons.copy_rounded,
                  size: 16,
                  color: copied ? colors.income : colors.textPrimary,
                ),
                label: Text(copied ? 'Copied CSV' : 'Copy CSV'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
