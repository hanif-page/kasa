import 'package:flutter/material.dart';

import 'package:kasa_app/theme/theme.dart';

import 'privacy_masked_text.dart';

/// Ledger row for income, expense, and linked pocket-to-pocket transfers.
///
/// Renders `transfer_in` and `transfer_out` with a distinct `↔` indicator and
/// transfer semantic color so users immediately distinguish excluded transfers.
class TransactionRow extends StatelessWidget {
  const TransactionRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.formattedAmount,
    required this.txType,
    required this.isPrivate,
    this.categoryLabel,
    this.pocketLabel,
    this.wide = false,
    this.onTap,
    this.onEdit,
    this.onDelete,
  });

  final String title;
  final String subtitle;
  final String formattedAmount;
  final String txType;
  final bool isPrivate;
  final String? categoryLabel;
  final String? pocketLabel;
  final bool wide;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  bool get _isTransfer => txType == 'transfer_in' || txType == 'transfer_out';
  bool get _isIncome => txType == 'income';

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final visual = _resolveVisual(colors);

    return Material(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: KasaSpacing.lg,
            vertical: wide ? KasaSpacing.md : KasaSpacing.md,
          ),
          child: wide
              ? _buildWideLayout(colors, visual)
              : _buildCompactLayout(colors, visual),
        ),
      ),
    );
  }

  _TxVisual _resolveVisual(KasaColors colors) {
    if (_isTransfer) {
      return _TxVisual(
        label: txType == 'transfer_out' ? 'Transfer out' : 'Transfer in',
        shortLabel: 'Transfer',
        foreground: colors.transfer,
        background: colors.bgTransfer,
        amountColor: colors.transfer,
        glyph: '↔',
        icon: Icons.swap_horiz_rounded,
      );
    }
    if (_isIncome) {
      return _TxVisual(
        label: 'Income',
        shortLabel: 'Income',
        foreground: colors.income,
        background: colors.bgIncome,
        amountColor: colors.income,
        glyph: null,
        icon: Icons.south_west_rounded,
      );
    }
    return _TxVisual(
      label: 'Expense',
      shortLabel: 'Expense',
      foreground: colors.expense,
      background: colors.bgExpense,
      amountColor: colors.expense,
      glyph: null,
      icon: Icons.north_east_rounded,
    );
  }

  Widget _buildIconBadge(_TxVisual visual) {
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: visual.background,
        borderRadius: BorderRadius.circular(KasaRadii.sm),
      ),
      child: visual.glyph != null
          ? Text(
              visual.glyph!,
              style: KasaTypography.pocketBalance.copyWith(
                color: visual.foreground,
                height: 1.0,
              ),
            )
          : Icon(visual.icon, size: 18, color: visual.foreground),
    );
  }

  Widget _buildWideLayout(KasaColors colors, _TxVisual visual) {
    return Row(
      children: [
        _buildIconBadge(visual),
        const SizedBox(width: KasaSpacing.md),
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KasaTypography.rowTitle.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KasaTypography.timestamp.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: KasaSpacing.md),
        Expanded(
          flex: 2,
          child: Text(
            _isTransfer ? '↔ Transfer' : (categoryLabel ?? '—'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: KasaTypography.timestamp.copyWith(
              color: _isTransfer ? colors.transfer : colors.textSecondary,
              fontWeight: _isTransfer ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ),
        const SizedBox(width: KasaSpacing.md),
        Expanded(
          flex: 2,
          child: Text(
            pocketLabel ?? '—',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: KasaTypography.timestamp.copyWith(
              color: colors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: KasaSpacing.md),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: KasaSpacing.sm,
            vertical: 3,
          ),
          decoration: BoxDecoration(
            color: visual.background,
            borderRadius: BorderRadius.circular(KasaRadii.pill),
          ),
          child: Text(
            visual.shortLabel,
            style: KasaTypography.statusLabel.copyWith(
              fontSize: 10,
              color: visual.foreground,
            ),
          ),
        ),
        const SizedBox(width: KasaSpacing.lg),
        SizedBox(
          width: 132,
          child: PrivacyMaskedText(
            formattedAmount,
            isPrivate: isPrivate,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: KasaTypography.rowTitle.copyWith(
              fontWeight: FontWeight.w600,
              color: visual.amountColor,
            ),
          ),
        ),
        if (onEdit != null || onDelete != null) ...[
          const SizedBox(width: KasaSpacing.sm),
          _buildActionButtons(colors),
        ],
      ],
    );
  }

  Widget _buildCompactLayout(KasaColors colors, _TxVisual visual) {
    final metaParts = <String>[
      if (_isTransfer)
        '↔ Transfer'
      else if (categoryLabel != null && categoryLabel!.isNotEmpty)
        categoryLabel!,
      if (pocketLabel != null && pocketLabel!.isNotEmpty) pocketLabel!,
      if (subtitle.isNotEmpty) subtitle,
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _buildIconBadge(visual),
        const SizedBox(width: KasaSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KasaTypography.rowTitle.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              if (metaParts.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  metaParts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KasaTypography.timestamp.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: KasaSpacing.md),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            PrivacyMaskedText(
              formattedAmount,
              isPrivate: isPrivate,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: KasaTypography.rowTitle.copyWith(
                fontWeight: FontWeight.w600,
                color: visual.amountColor,
              ),
            ),
            if (_isTransfer) ...[
              const SizedBox(height: 2),
              Text(
                visual.label,
                style: KasaTypography.statusLabel.copyWith(
                  fontSize: 10,
                  color: colors.transfer,
                ),
              ),
            ],
          ],
        ),
        if (onEdit != null || onDelete != null) ...[
          const SizedBox(width: KasaSpacing.xs),
          _buildActionButtons(colors),
        ],
      ],
    );
  }

  Widget _buildActionButtons(KasaColors colors) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onEdit != null)
          IconButton(
            onPressed: onEdit,
            tooltip: 'Edit transaction',
            icon: Icon(
              Icons.edit_outlined,
              size: 18,
              color: colors.textSecondary,
            ),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
          ),
        if (onDelete != null)
          IconButton(
            onPressed: onDelete,
            tooltip: 'Delete transaction',
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 18,
              color: colors.textSecondary,
            ),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            padding: EdgeInsets.zero,
          ),
      ],
    );
  }
}

class _TxVisual {
  const _TxVisual({
    required this.label,
    required this.shortLabel,
    required this.foreground,
    required this.background,
    required this.amountColor,
    required this.glyph,
    required this.icon,
  });

  final String label;
  final String shortLabel;
  final Color foreground;
  final Color background;
  final Color amountColor;
  final String? glyph;
  final IconData icon;
}
