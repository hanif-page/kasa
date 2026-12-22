import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/core/money.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';
import 'package:kasa_app/data/repositories/pocket_repository.dart';
import 'package:kasa_app/data/repositories/transaction_repository.dart';
import 'package:kasa_app/features/pockets/pocket_dialogs.dart';
import 'package:kasa_app/features/quick_entry/quick_entry_sheet.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

/// Mobile push wrapper around [PocketDetailView].
class PocketDetailScreen extends StatelessWidget {
  const PocketDetailScreen({
    super.key,
    required this.pocketId,
  });

  final String pocketId;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: const Text('Pocket Detail'),
        backgroundColor: colors.canvas,
        surfaceTintColor: Colors.transparent,
      ),
      body: PocketDetailView(
        pocketId: pocketId,
        embedded: false,
        onClose: () => Navigator.of(context).maybePop(),
      ),
    );
  }
}

/// Reusable Pocket Detail view rendered both as a pushed screen on Phone and
/// embedded inside the Tablet/Desktop split master-detail pane.
class PocketDetailView extends StatefulWidget {
  const PocketDetailView({
    super.key,
    required this.pocketId,
    this.embedded = false,
    this.onClose,
  });

  final String pocketId;
  final bool embedded;
  final VoidCallback? onClose;

  @override
  State<PocketDetailView> createState() => _PocketDetailViewState();
}

class _PocketDetailViewState extends State<PocketDetailView> {
  static final DateFormat _dateFormat = DateFormat('dd MMM yyyy, HH:mm');

  Future<void> _deletePocket(PocketWithBalance item) async {
    final confirmed = await confirmSoftDeletePocket(context, item.pocket);
    if (!confirmed || !mounted) return;

    final controller = KasaScope.read(context);
    final userId = controller.userId;
    if (userId == null) return;

    try {
      await controller.pockets.softDeletePocket(
        userId: userId,
        pocketId: item.pocket.id,
      );
      unawaited(controller.syncNow());
      if (mounted) {
        widget.onClose?.call();
      }
    } on KasaException catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err.message)),
        );
      }
    }
  }

  Future<void> _deleteTransaction(TransactionListItem item) async {
    final colors = KasaColors.of(context);
    final isTransfer = item.isTransfer;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isTransfer ? 'Delete transfer?' : 'Delete transaction?'),
        content: Text(
          isTransfer
              ? 'Both legs of this transfer will be removed from your pockets and synced across devices.'
              : 'This transaction will be removed from your pocket balance and synced across devices.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: colors.expense,
              foregroundColor: colors.brandOnPrimary,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final controller = KasaScope.read(context);
    final userId = controller.userId;
    if (userId == null) return;

    try {
      await controller.transactions.softDeleteTransaction(
        userId: userId,
        transactionId: item.transaction.id,
      );
      unawaited(controller.syncNow());
    } on KasaException catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err.message)),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = KasaScope.of(context);
    final colors = KasaColors.of(context);
    final userId = controller.userId ?? '';

    return StreamBuilder<List<PocketGroupWithPockets>>(
      stream: controller.pockets.watchGroupedPockets(userId),
      builder: (context, groupSnapshot) {
        final groups = groupSnapshot.data;
        PocketWithBalance? target;
        String groupName = '';

        if (groups != null) {
          for (final g in groups) {
            for (final p in g.pockets) {
              if (p.pocket.id == widget.pocketId) {
                target = p;
                groupName = g.group.name;
                break;
              }
            }
            if (target != null) break;
          }
        }

        if (groups == null) {
          return const SizedBox.shrink();
        }

        if (target == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 36,
                    color: colors.textMuted,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Pocket not found',
                    style: KasaTypography.pocketBalance.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'This pocket may have been deleted.',
                    style: KasaTypography.timestamp.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  if (widget.onClose != null) ...[
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: widget.onClose,
                      child: const Text('Back to Pockets'),
                    ),
                  ],
                ],
              ),
            ),
          );
        }

        final pocketItem = target;
        final pocket = pocketItem.pocket;
        final isPluang = pocket.pocketType == PocketTypes.investmentPluang;
        final isManualInv = pocket.pocketType == PocketTypes.investmentManual;
        final isReadOnly = isPluang && controller.pluangEnabled;
        final isPluangExpired =
            isReadOnly && controller.pluangStatus == 'expired';
        final latestVal = pocketItem.latestValuation;

        final formattedBalance = MoneyFormat.format(
          pocketItem.balanceMinor,
          currencyCode: pocket.currencyCode,
        );

        return StreamBuilder<List<TransactionListItem>>(
          stream: controller.transactions.watchTransactions(
            userId,
            filter: TransactionFilter(pocketId: pocket.id),
          ),
          builder: (context, txSnapshot) {
            final txs = txSnapshot.data ?? const <TransactionListItem>[];

            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.all(widget.embedded ? 20 : 16),
                  sliver: SliverList.list(
                    children: [
                      if (widget.embedded) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    groupName,
                                    style: KasaTypography.statusLabel.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    pocket.name,
                                    style: KasaTypography.sectionTitle.copyWith(
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (widget.onClose != null)
                              IconButton(
                                onPressed: widget.onClose,
                                icon: const Icon(Icons.close_rounded),
                                tooltip: 'Close detail',
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],
                      KasaCard(
                        padding: const EdgeInsets.all(20),
                        color: colors.surface,
                        borderColor:
                            isPluangExpired ? colors.warning : colors.border,
                        radius: KasaRadii.lg,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _TypeBadge(
                                  pocketType: pocket.pocketType,
                                  isReadOnly: isReadOnly,
                                  isPluangExpired: isPluangExpired,
                                ),
                                if (!widget.embedded && groupName.isNotEmpty)
                                  Text(
                                    groupName,
                                    style: KasaTypography.timestamp.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (!widget.embedded) ...[
                              Text(
                                pocket.name,
                                style: KasaTypography.sectionTitle.copyWith(
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            PrivacyMaskedText(
                              formattedBalance,
                              isPrivate: controller.privacyMode,
                              style: KasaTypography.displayAmount.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                            if (latestVal != null &&
                                (latestVal.usdValueCents != null ||
                                    latestVal.fxRateIdr != null)) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 12,
                                runSpacing: 4,
                                children: [
                                  if (latestVal.usdValueCents != null)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'USD snapshot: ',
                                          style:
                                              KasaTypography.timestamp.copyWith(
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                        PrivacyMaskedText(
                                          MoneyFormat.format(
                                            latestVal.usdValueCents!,
                                            currencyCode: 'USD',
                                          ),
                                          isPrivate: controller.privacyMode,
                                          style:
                                              KasaTypography.timestamp.copyWith(
                                            color: colors.textPrimary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  if (latestVal.fxRateIdr != null)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'FX: ',
                                          style:
                                              KasaTypography.timestamp.copyWith(
                                            color: colors.textSecondary,
                                          ),
                                        ),
                                        PrivacyMaskedText(
                                          '${MoneyFormat.format(latestVal.fxRateIdr!, currencyCode: 'IDR')}/USD',
                                          isPrivate: controller.privacyMode,
                                          style:
                                              KasaTypography.timestamp.copyWith(
                                            color: colors.textSecondary,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Valuation date: ${latestVal.recordedDate}',
                                style: KasaTypography.tabular(
                                  KasaTypography.timestamp.copyWith(
                                    color: colors.textMuted,
                                  ),
                                ),
                              ),
                            ],
                            if (isReadOnly) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isPluangExpired
                                      ? colors.bgWarning
                                      : colors.surfaceSubtle,
                                  borderRadius:
                                      BorderRadius.circular(KasaRadii.md),
                                  border: Border.all(
                                    color: isPluangExpired
                                        ? colors.warning
                                        : colors.border,
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      isPluangExpired
                                          ? Icons.warning_amber_rounded
                                          : Icons.lock_outline_rounded,
                                      size: 18,
                                      color: isPluangExpired
                                          ? colors.textWarning
                                          : colors.textSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        isPluangExpired
                                            ? 'Pluang session expired. Showing your last cached offline balance. Reconnect Pluang to refresh.'
                                            : 'Read-only pocket synced automatically from Pluang. Disable Pluang Sync in Settings for manual edits.',
                                        style:
                                            KasaTypography.timestamp.copyWith(
                                          color: isPluangExpired
                                              ? colors.textWarning
                                              : colors.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (!isReadOnly) ...[
                                  FilledButton.icon(
                                    onPressed: () => showQuickEntrySheet(
                                      context,
                                      initialPocketId: pocket.id,
                                      initialMode: 'expense',
                                    ),
                                    icon: const Icon(
                                      Icons.add_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Log'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => showQuickEntrySheet(
                                      context,
                                      initialPocketId: pocket.id,
                                      initialMode: 'transfer',
                                    ),
                                    icon: const Icon(
                                      Icons.swap_horiz_rounded,
                                      size: 18,
                                    ),
                                    label: const Text('Transfer'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () {
                                      if (isManualInv) {
                                        showManualInvestmentDialog(
                                          context,
                                          editingPocket: pocket,
                                        );
                                      } else {
                                        showCreateOrEditPocketDialog(
                                          context,
                                          editingPocket: pocket,
                                        );
                                      }
                                    },
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Edit'),
                                  ),
                                  TextButton.icon(
                                    onPressed: () => _deletePocket(pocketItem),
                                    style: TextButton.styleFrom(
                                      foregroundColor: colors.expense,
                                    ),
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('Delete'),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Text(
                            'Activity',
                            style: KasaTypography.pocketBalance.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceSubtle,
                              borderRadius:
                                  BorderRadius.circular(KasaRadii.pill),
                            ),
                            child: Text(
                              '${txs.length}',
                              style: KasaTypography.tabular(
                                KasaTypography.statusLabel.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (txs.isEmpty)
                        KasaCard(
                          padding: const EdgeInsets.all(24),
                          color: colors.surface,
                          borderColor: colors.border,
                          child: Column(
                            children: [
                              Icon(
                                Icons.receipt_long_outlined,
                                size: 32,
                                color: colors.textMuted,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'No activity in this pocket yet',
                                style: KasaTypography.rowTitle.copyWith(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                isReadOnly
                                    ? 'Balances update automatically whenever Pluang sync completes.'
                                    : 'Tap “Log” above to record an income, expense, or transfer.',
                                textAlign: TextAlign.center,
                                style: KasaTypography.timestamp.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        KasaCard(
                          padding: EdgeInsets.zero,
                          color: colors.surface,
                          borderColor: colors.border,
                          child: Column(
                            children: [
                              for (var i = 0; i < txs.length; i++) ...[
                                _buildTxRow(txs[i], isReadOnly),
                                if (i < txs.length - 1)
                                  Divider(
                                    height: 1,
                                    thickness: 1,
                                    color: colors.border,
                                  ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildTxRow(TransactionListItem item, bool isReadOnly) {
    final controller = KasaScope.of(context);
    final tx = item.transaction;
    final localTime = tx.occurredAt.toLocal();

    String title;
    if (item.isTransfer) {
      final counterparty = item.counterpartyPocketName ?? 'Pocket';
      title = tx.type == TransactionTypes.transferOut
          ? 'Transfer to $counterparty'
          : 'Transfer from $counterparty';
    } else if (tx.note != null && tx.note!.isNotEmpty) {
      title = tx.note!;
    } else {
      title = item.category?.name ??
          (tx.type == TransactionTypes.income ? 'Income' : 'Expense');
    }

    final subtitle = item.isTransfer && tx.note != null && tx.note!.isNotEmpty
        ? '${_dateFormat.format(localTime)} • ${tx.note}'
        : _dateFormat.format(localTime);

    final formattedAmount = MoneyFormat.format(
      tx.amountMinor,
      currencyCode: item.currencyCode,
      signed: true,
    );

    return TransactionRow(
      title: title,
      subtitle: subtitle,
      formattedAmount: formattedAmount,
      txType: tx.type,
      isPrivate: controller.privacyMode,
      categoryLabel: item.category?.name,
      pocketLabel: item.pocketName,
      onTap: isReadOnly
          ? null
          : () => showQuickEntrySheet(context, editingItem: item),
      onEdit: isReadOnly
          ? null
          : () => showQuickEntrySheet(context, editingItem: item),
      onDelete: isReadOnly ? null : () => _deleteTransaction(item),
    );
  }
}

class _TypeBadge extends StatelessWidget {
  const _TypeBadge({
    required this.pocketType,
    required this.isReadOnly,
    required this.isPluangExpired,
  });

  final String pocketType;
  final bool isReadOnly;
  final bool isPluangExpired;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);

    final String label;
    final Color bg;
    final Color fg;
    final IconData icon;

    if (pocketType == PocketTypes.investmentPluang) {
      if (isPluangExpired) {
        label = 'Pluang • Session Expired';
        bg = colors.bgWarning;
        fg = colors.textWarning;
        icon = Icons.warning_amber_rounded;
      } else if (isReadOnly) {
        label = 'Pluang • Read-Only';
        bg = colors.bgAccent;
        fg = colors.income;
        icon = Icons.lock_outline_rounded;
      } else {
        label = 'Pluang • Manual';
        bg = colors.surfaceSubtle;
        fg = colors.textSecondary;
        icon = Icons.trending_up_rounded;
      }
    } else if (pocketType == PocketTypes.investmentManual) {
      label = 'Manual Investment';
      bg = colors.bgAccent;
      fg = colors.income;
      icon = Icons.trending_up_rounded;
    } else {
      label = 'Standard Pocket';
      bg = colors.surfaceSubtle;
      fg = colors.textSecondary;
      icon = Icons.account_balance_wallet_outlined;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(KasaRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 6),
          Text(
            label,
            style: KasaTypography.statusLabel.copyWith(color: fg),
          ),
        ],
      ),
    );
  }
}
