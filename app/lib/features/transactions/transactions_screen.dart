import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/core/cycle.dart';
import 'package:kasa_app/core/money.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';
import 'package:kasa_app/data/repositories/pocket_repository.dart';
import 'package:kasa_app/data/repositories/transaction_repository.dart';
import 'package:kasa_app/features/quick_entry/quick_entry_sheet.dart';
import 'package:kasa_app/features/transactions/export_dialog.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

/// Local-first Transactions Ledger screen reading exclusively from Drift streams.
///
/// Adapts between compact [TransactionRow] cards on Phone/Tablet and a crisp
/// multi-column table (`Date`, `Title/Note`, `Category`, `Pocket`, `Type`,
/// `Amount`, `Actions`) on Desktop (`>= 1200`).
class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

enum _TypeFilter { all, income, expense, transfer }

class _TransactionsScreenState extends State<TransactionsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _pocketFilterId;
  _TypeFilter _typeFilter = _TypeFilter.all;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final controller = KasaScope.of(context);
    final userId = controller.userId;

    if (userId == null) {
      return const SizedBox.shrink();
    }

    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = KasaBreakpoints.isDesktop(width);
    final isPhone = KasaBreakpoints.isPhone(width);
    final activeRange = controller.timeframePreset == TimeframePreset.allTime
        ? null
        : controller.activeDateRange();
    final repoTypeFilter = switch (_typeFilter) {
      _TypeFilter.income => TransactionTypes.income,
      _TypeFilter.expense => TransactionTypes.expense,
      _TypeFilter.all || _TypeFilter.transfer => null,
    };

    final activeFilter = TransactionFilter(
      searchQuery: _searchQuery.trim().isEmpty ? null : _searchQuery.trim(),
      pocketId: _pocketFilterId,
      type: repoTypeFilter,
      dateRange: activeRange,
    );

    return StreamBuilder<List<PocketGroupWithPockets>>(
      stream: controller.pockets.watchGroupedPockets(userId),
      builder: (context, pocketSnapshot) {
        final groups = pocketSnapshot.data ?? const [];
        final allPockets = <PocketWithBalance>[
          for (final g in groups) ...g.pockets,
        ];
        final pocketById = {
          for (final item in allPockets) item.pocket.id: item.pocket,
        };
        final readOnlyPocketIds = {
          if (controller.pluangEnabled)
            for (final item in allPockets)
              if (item.pocket.pocketType == PocketTypes.investmentPluang)
                item.pocket.id,
        };
        final safePocketFilterId =
            _pocketFilterId != null && pocketById.containsKey(_pocketFilterId)
                ? _pocketFilterId
                : null;

        final effectiveFilter = TransactionFilter(
          searchQuery: activeFilter.searchQuery,
          pocketId: safePocketFilterId,
          type: activeFilter.type,
          dateRange: activeFilter.dateRange,
        );

        return StreamBuilder<List<TransactionListItem>>(
          stream: controller.transactions.watchTransactions(
            userId,
            filter: effectiveFilter,
          ),
          builder: (context, txSnapshot) {
            final rawItems = txSnapshot.data ?? const [];
            final items = _typeFilter == _TypeFilter.transfer
                ? rawItems.where((item) => item.isTransfer).toList()
                : rawItems;
            final hasActiveFilters = _searchQuery.trim().isNotEmpty ||
                safePocketFilterId != null ||
                _typeFilter != _TypeFilter.all;

            return Padding(
              padding: EdgeInsets.all(isPhone ? 16 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(
                    context: context,
                    colors: colors,
                    isPhone: isPhone,
                    activeFilter: effectiveFilter,
                    activePocketName: safePocketFilterId == null
                        ? null
                        : pocketById[safePocketFilterId]?.name,
                  ),
                  const SizedBox(height: 16),
                  _buildTimeframeStrip(
                    context: context,
                    colors: colors,
                    preset: controller.timeframePreset,
                    range: controller.activeDateRange(),
                  ),
                  const SizedBox(height: 12),
                  _buildFilterBar(
                    colors: colors,
                    isPhone: isPhone,
                    pockets: allPockets,
                    selectedPocketId: safePocketFilterId,
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: items.isEmpty
                        ? _buildEmptyState(
                            context: context,
                            colors: colors,
                            hasActiveFilters: hasActiveFilters,
                            hasLoadedOnce: txSnapshot.hasData,
                          )
                        : isDesktop
                            ? _buildDesktopTable(
                                context: context,
                                colors: colors,
                                items: items,
                                isPrivate: controller.privacyMode,
                                readOnlyPocketIds: readOnlyPocketIds,
                              )
                            : _buildCompactList(
                                context: context,
                                colors: colors,
                                items: items,
                                isPrivate: controller.privacyMode,
                                readOnlyPocketIds: readOnlyPocketIds,
                                showWideRow: !isPhone,
                              ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildHeader({
    required BuildContext context,
    required KasaColors colors,
    required bool isPhone,
    required TransactionFilter activeFilter,
    required String? activePocketName,
  }) {
    final actions = [
      OutlinedButton.icon(
        onPressed: () => showExportDialog(
          context,
          activeFilter: activeFilter,
          activePocketName: activePocketName,
          transfersOnly: _typeFilter == _TypeFilter.transfer,
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.textPrimary,
          backgroundColor: colors.surface,
          side: BorderSide(color: colors.border),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        icon: const Icon(Icons.download_rounded, size: 18),
        label: const Text('Export'),
      ),
      if (!isPhone) ...[
        const SizedBox(width: 8),
        FilledButton.icon(
          onPressed: () => showQuickEntrySheet(
            context,
            initialPocketId: _pocketFilterId,
          ),
          style: FilledButton.styleFrom(
            backgroundColor: colors.brandPrimary,
            foregroundColor: colors.brandOnPrimary,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Add'),
        ),
      ],
    ];

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Transactions',
                style: KasaTypography.sectionTitle.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Instant local ledger · Transfers excluded from analytics',
                style: KasaTypography.timestamp.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        ...actions,
      ],
    );
  }

  Widget _buildTimeframeStrip({
    required BuildContext context,
    required KasaColors colors,
    required TimeframePreset preset,
    required DateRange? range,
  }) {
    final cycleLabel = preset == TimeframePreset.activeCycle && range != null
        ? 'Active Cycle · ${_formatRange(range)}'
        : 'Active Cycle';
    final customLabel = preset == TimeframePreset.customRange && range != null
        ? 'Custom · ${_formatRange(range)}'
        : 'Custom Range';

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FilterPill(
            label: cycleLabel,
            selected: preset == TimeframePreset.activeCycle,
            tabular: true,
            onTap: () => KasaScope.read(context).setTimeframe(
              TimeframePreset.activeCycle,
            ),
          ),
          const SizedBox(width: 8),
          _FilterPill(
            label: 'All-Time',
            selected: preset == TimeframePreset.allTime,
            onTap: () => KasaScope.read(context).setTimeframe(
              TimeframePreset.allTime,
            ),
          ),
          const SizedBox(width: 8),
          _FilterPill(
            label: 'Last 30 Days',
            selected: preset == TimeframePreset.last30Days,
            onTap: () => KasaScope.read(context).setTimeframe(
              TimeframePreset.last30Days,
            ),
          ),
          const SizedBox(width: 8),
          _FilterPill(
            label: customLabel,
            icon: Icons.date_range_rounded,
            selected: preset == TimeframePreset.customRange,
            tabular: true,
            onTap: () => _pickCustomRange(context, range),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar({
    required KasaColors colors,
    required bool isPhone,
    required List<PocketWithBalance> pockets,
    required String? selectedPocketId,
  }) {
    final searchField = TextField(
      controller: _searchController,
      onChanged: (value) {
        setState(() {
          _searchQuery = value;
        });
      },
      style: KasaTypography.rowTitle.copyWith(color: colors.textPrimary),
      decoration: InputDecoration(
        hintText: 'Search note or category...',
        hintStyle: KasaTypography.rowTitle.copyWith(color: colors.textMuted),
        prefixIcon: Icon(
          Icons.search_rounded,
          size: 18,
          color: colors.textMuted,
        ),
        suffixIcon: _searchQuery.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                onPressed: () {
                  _searchController.clear();
                  setState(() {
                    _searchQuery = '';
                  });
                },
                icon: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: colors.textSecondary,
                ),
              ),
        filled: true,
        fillColor: colors.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.brandAccent),
        ),
      ),
    );

    final pocketDropdown = DropdownButtonFormField<String?>(
      key: ValueKey('pocket_filter:$selectedPocketId'),
      initialValue: selectedPocketId,
      isExpanded: true,
      dropdownColor: colors.surface,
      icon: Icon(
        Icons.keyboard_arrow_down_rounded,
        size: 18,
        color: colors.textSecondary,
      ),
      style: KasaTypography.rowTitle.copyWith(color: colors.textPrimary),
      decoration: InputDecoration(
        filled: true,
        fillColor: colors.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.border),
        ),
      ),
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('All pockets'),
        ),
        for (final item in pockets)
          DropdownMenuItem<String?>(
            value: item.pocket.id,
            child: Text(
              item.pocket.name,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) {
        setState(() {
          _pocketFilterId = value;
        });
      },
    );

    final typeChips = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FilterPill(
            label: 'All',
            selected: _typeFilter == _TypeFilter.all,
            onTap: () => setState(() => _typeFilter = _TypeFilter.all),
          ),
          const SizedBox(width: 6),
          _FilterPill(
            label: 'Income',
            selected: _typeFilter == _TypeFilter.income,
            accentColor: colors.income,
            onTap: () => setState(() => _typeFilter = _TypeFilter.income),
          ),
          const SizedBox(width: 6),
          _FilterPill(
            label: 'Expense',
            selected: _typeFilter == _TypeFilter.expense,
            accentColor: colors.expense,
            onTap: () => setState(() => _typeFilter = _TypeFilter.expense),
          ),
          const SizedBox(width: 6),
          _FilterPill(
            label: 'Transfer',
            selected: _typeFilter == _TypeFilter.transfer,
            accentColor: colors.transfer,
            onTap: () => setState(() => _typeFilter = _TypeFilter.transfer),
          ),
        ],
      ),
    );

    if (isPhone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          searchField,
          const SizedBox(height: 8),
          pocketDropdown,
          const SizedBox(height: 8),
          typeChips,
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(flex: 3, child: searchField),
            const SizedBox(width: 12),
            SizedBox(width: 210, child: pocketDropdown),
            const SizedBox(width: 12),
            Flexible(flex: 3, child: typeChips),
          ],
        ),
      ],
    );
  }

  Widget _buildEmptyState({
    required BuildContext context,
    required KasaColors colors,
    required bool hasActiveFilters,
    required bool hasLoadedOnce,
  }) {
    if (!hasLoadedOnce) {
      return const SizedBox.shrink();
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: KasaCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: colors.surfaceSubtle,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  hasActiveFilters
                      ? Icons.filter_list_off_rounded
                      : Icons.receipt_long_outlined,
                  color: colors.textMuted,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                hasActiveFilters
                    ? 'No matching transactions'
                    : 'No transactions yet',
                style: KasaTypography.pocketBalance.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                hasActiveFilters
                    ? 'Try adjusting your search query, pocket, type, or date range.'
                    : 'Record an expense, income, or pocket transfer to build your local ledger.',
                textAlign: TextAlign.center,
                style: KasaTypography.timestamp.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              if (hasActiveFilters)
                OutlinedButton(
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                      _pocketFilterId = null;
                      _typeFilter = _TypeFilter.all;
                    });
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.textPrimary,
                    side: BorderSide(color: colors.border),
                  ),
                  child: const Text('Clear filters'),
                )
              else
                FilledButton.icon(
                  onPressed: () => showQuickEntrySheet(context),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.brandPrimary,
                    foregroundColor: colors.brandOnPrimary,
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add transaction'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactList({
    required BuildContext context,
    required KasaColors colors,
    required List<TransactionListItem> items,
    required bool isPrivate,
    required Set<String> readOnlyPocketIds,
    required bool showWideRow,
  }) {
    return KasaCard(
      padding: EdgeInsets.zero,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: items.length,
        separatorBuilder: (_, __) => Divider(
          height: 1,
          color: colors.border,
          indent: 16,
          endIndent: 16,
        ),
        itemBuilder: (context, index) {
          final item = items[index];
          final isReadOnly = _isItemReadOnly(item, readOnlyPocketIds);
          final formattedAmount = MoneyFormat.format(
            item.transaction.amountMinor,
            currencyCode: item.currencyCode,
            signed: true,
          );
          final title = _titleForItem(item);
          final subtitle = DateFormat('d MMM yyyy · HH:mm')
              .format(item.transaction.occurredAt.toLocal());
          final pocketLabel = _pocketDisplay(item);
          final categoryLabel =
              item.isTransfer ? 'Transfer' : (item.category?.name ?? '—');

          return TransactionRow(
            title: title,
            subtitle: subtitle,
            formattedAmount: formattedAmount,
            txType: item.transaction.type,
            isPrivate: isPrivate,
            categoryLabel: categoryLabel,
            pocketLabel: pocketLabel,
            wide: showWideRow,
            onTap: isReadOnly
                ? null
                : () => showQuickEntrySheet(context, editingItem: item),
            onEdit: isReadOnly
                ? null
                : () => showQuickEntrySheet(context, editingItem: item),
            onDelete:
                isReadOnly ? null : () => _confirmAndDelete(context, item),
          );
        },
      ),
    );
  }

  Widget _buildDesktopTable({
    required BuildContext context,
    required KasaColors colors,
    required List<TransactionListItem> items,
    required bool isPrivate,
    required Set<String> readOnlyPocketIds,
  }) {
    return KasaCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: colors.surfaceSubtle,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(16)),
              border: Border(bottom: BorderSide(color: colors.border)),
            ),
            child: Row(
              children: [
                _TableHeader('Date', width: 132),
                const Expanded(flex: 3, child: _TableHeader('Title / Note')),
                const Expanded(flex: 2, child: _TableHeader('Category')),
                const Expanded(flex: 2, child: _TableHeader('Pocket')),
                _TableHeader('Type', width: 112),
                _TableHeader(
                  'Amount',
                  width: 156,
                  align: TextAlign.right,
                ),
                const _TableHeader(
                  'Actions',
                  width: 88,
                  align: TextAlign.right,
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, __) =>
                  Divider(height: 1, color: colors.border),
              itemBuilder: (context, index) {
                final item = items[index];
                final isReadOnly = _isItemReadOnly(item, readOnlyPocketIds);
                final formattedAmount = MoneyFormat.format(
                  item.transaction.amountMinor,
                  currencyCode: item.currencyCode,
                  signed: true,
                );
                final amountColor = _amountColor(item.transaction.type, colors);

                return InkWell(
                  onTap: isReadOnly
                      ? null
                      : () => showQuickEntrySheet(context, editingItem: item),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 132,
                          child: Text(
                            DateFormat('d MMM yy · HH:mm')
                                .format(item.transaction.occurredAt.toLocal()),
                            style: KasaTypography.tabular(
                              KasaTypography.timestamp.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: Text(
                              _titleForItem(item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KasaTypography.rowTitle.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: Text(
                              item.isTransfer
                                  ? '↔ Transfer'
                                  : (item.category?.name ?? '—'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KasaTypography.timestamp.copyWith(
                                color: item.isTransfer
                                    ? colors.transfer
                                    : colors.textSecondary,
                                fontWeight: item.isTransfer
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: Text(
                              _pocketDisplay(item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KasaTypography.timestamp.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 112,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _TypeBadge(txType: item.transaction.type),
                          ),
                        ),
                        SizedBox(
                          width: 156,
                          child: PrivacyMaskedText(
                            formattedAmount,
                            isPrivate: isPrivate,
                            textAlign: TextAlign.right,
                            style: KasaTypography.tabular(
                              KasaTypography.rowTitle.copyWith(
                                color: amountColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 88,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: isReadOnly
                                ? [
                                    Tooltip(
                                      message: 'Read-only Pluang entry',
                                      child: Icon(
                                        Icons.lock_outline_rounded,
                                        size: 16,
                                        color: colors.textMuted,
                                      ),
                                    ),
                                  ]
                                : [
                                    IconButton(
                                      tooltip: 'Edit',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => showQuickEntrySheet(
                                        context,
                                        editingItem: item,
                                      ),
                                      icon: Icon(
                                        Icons.edit_outlined,
                                        size: 18,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () =>
                                          _confirmAndDelete(context, item),
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 18,
                                        color: colors.expense,
                                      ),
                                    ),
                                  ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surfaceSubtle,
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(16)),
              border: Border(top: BorderSide(color: colors.border)),
            ),
            child: Row(
              children: [
                Text(
                  '${items.length} ${items.length == 1 ? 'entry' : 'entries'}',
                  style: KasaTypography.tabular(
                    KasaTypography.timestamp.copyWith(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  'Transfers are excluded from Income & Expense KPIs',
                  style: KasaTypography.timestamp.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _isItemReadOnly(
    TransactionListItem item,
    Set<String> readOnlyPocketIds,
  ) {
    if (readOnlyPocketIds.isEmpty) {
      return false;
    }
    if (readOnlyPocketIds.contains(item.transaction.pocketId)) {
      return true;
    }
    if (item.counterpartyPocketId != null &&
        readOnlyPocketIds.contains(item.counterpartyPocketId)) {
      return true;
    }
    return false;
  }

  String _titleForItem(TransactionListItem item) {
    final note = item.transaction.note?.trim();
    if (note != null && note.isNotEmpty) {
      return note;
    }
    if (item.isTransfer) {
      return _pocketDisplay(item);
    }
    return item.category?.name ?? 'Transaction';
  }

  String _pocketDisplay(TransactionListItem item) {
    if (!item.isTransfer || item.counterpartyPocketName == null) {
      return item.pocketName;
    }
    if (item.transaction.type == TransactionTypes.transferOut) {
      return '${item.pocketName} ↔ ${item.counterpartyPocketName}';
    }
    return '${item.counterpartyPocketName} ↔ ${item.pocketName}';
  }

  Color _amountColor(String txType, KasaColors colors) {
    switch (txType) {
      case TransactionTypes.income:
        return colors.income;
      case TransactionTypes.expense:
        return colors.expense;
      case TransactionTypes.transferIn:
      case TransactionTypes.transferOut:
        return colors.transfer;
      default:
        return colors.textPrimary;
    }
  }

  String _formatRange(DateRange range) {
    final inclusiveEnd = range.end.subtract(const Duration(days: 1));
    final startLocal = range.start.toLocal();
    final endLocal = inclusiveEnd.toLocal();
    if (startLocal.year == endLocal.year) {
      return '${DateFormat('d MMM').format(startLocal)} – ${DateFormat('d MMM yyyy').format(endLocal)}';
    }
    return '${DateFormat('d MMM yyyy').format(startLocal)} – ${DateFormat('d MMM yyyy').format(endLocal)}';
  }

  Future<void> _pickCustomRange(
    BuildContext context,
    DateRange? currentRange,
  ) async {
    final now = DateTime.now();
    final initialRange = currentRange != null
        ? DateTimeRange(
            start: currentRange.start.toLocal(),
            end: currentRange.end.subtract(const Duration(days: 1)).toLocal(),
          )
        : DateTimeRange(
            start: now.subtract(const Duration(days: 29)),
            end: now,
          );

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange: initialRange,
    );
    if (picked == null || !context.mounted) {
      return;
    }

    final utcStart = DateTime.utc(
      picked.start.year,
      picked.start.month,
      picked.start.day,
    );
    final utcEndExclusive = DateTime.utc(
      picked.end.year,
      picked.end.month,
      picked.end.day,
    ).add(const Duration(days: 1));

    KasaScope.read(context).setTimeframe(
      TimeframePreset.customRange,
      customRange: DateRange(start: utcStart, end: utcEndExclusive),
    );
  }

  Future<void> _confirmAndDelete(
    BuildContext context,
    TransactionListItem item,
  ) async {
    final colors = KasaColors.of(context);
    final controller = KasaScope.read(context);
    final userId = controller.userId;
    if (userId == null) {
      return;
    }

    final formattedAmount = MoneyFormat.format(
      item.transaction.amountMinor,
      currencyCode: item.currencyCode,
      signed: true,
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.border),
        ),
        title: Text(
          item.isTransfer ? 'Delete transfer?' : 'Delete transaction?',
          style: KasaTypography.sectionTitle.copyWith(
            color: colors.textPrimary,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.isTransfer
                  ? 'Both legs of this transfer will be removed (${_pocketDisplay(item)}).'
                  : 'This entry will be soft-deleted and synced across your devices.',
              style: KasaTypography.rowTitle.copyWith(
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceSubtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _titleForItem(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: KasaTypography.rowTitle.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  PrivacyMaskedText(
                    formattedAmount,
                    isPrivate: controller.privacyMode,
                    style: KasaTypography.tabular(
                      KasaTypography.rowTitle.copyWith(
                        color: _amountColor(item.transaction.type, colors),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              'Cancel',
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: colors.expense,
              foregroundColor:
                  ThemeData.estimateBrightnessForColor(colors.expense) ==
                          Brightness.dark
                      ? colors.brandHeroInk
                      : colors.brandHero,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    try {
      await controller.transactions.softDeleteTransaction(
        userId: userId,
        transactionId: item.transaction.id,
      );
      unawaited(controller.syncNow());
    } on KasaException catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } catch (error) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete transaction: $error')),
      );
    }
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.accentColor,
    this.tabular = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? accentColor;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final activeColor = accentColor ?? colors.brandPrimary;
    final fg = selected
        ? (accentColor != null ? accentColor! : colors.brandOnPrimary)
        : colors.textSecondary;
    final bg = selected
        ? (accentColor != null
            ? accentColor!.withValues(alpha: 0.14)
            : activeColor)
        : colors.surface;
    final border = selected ? activeColor : colors.border;

    final baseStyle = KasaTypography.statusLabel.copyWith(
      color: fg,
      fontSize: 12,
    );

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: tabular ? KasaTypography.tabular(baseStyle) : baseStyle,
            ),
          ],
        ),
      ),
    );
  }
}

class _TableHeader extends StatelessWidget {
  const _TableHeader(
    this.label, {
    this.width,
    this.align = TextAlign.left,
  });

  final String label;
  final double? width;
  final TextAlign align;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final text = Text(
      label,
      textAlign: align,
      style: KasaTypography.statusLabel.copyWith(
        color: colors.textMuted,
      ),
    );
    if (width != null) {
      return SizedBox(width: width, child: text);
    }
    return text;
  }
}

class _TypeBadge extends StatelessWidget {
  const _TypeBadge({required this.txType});

  final String txType;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final (label, color) = switch (txType) {
      TransactionTypes.income => ('Income', colors.income),
      TransactionTypes.expense => ('Expense', colors.expense),
      TransactionTypes.transferIn => ('Transfer In', colors.transfer),
      TransactionTypes.transferOut => ('Transfer Out', colors.transfer),
      _ => (txType, colors.textSecondary),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: KasaTypography.statusLabel.copyWith(color: color),
      ),
    );
  }
}
