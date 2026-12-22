import 'package:flutter/material.dart';

import 'package:kasa_app/theme/theme.dart';

import 'kasa_card.dart';
import 'privacy_masked_text.dart';

/// Displays an individual pocket balance card with optional investment/Pluang
/// status badges and Privacy Mode masking.
class PocketCard extends StatelessWidget {
  const PocketCard({
    super.key,
    required this.name,
    required this.formattedBalance,
    required this.isPrivate,
    this.pocketType = 'standard',
    this.subtitle,
    this.usdEquivalent,
    this.pluangExpired = false,
    this.selected = false,
    this.onTap,
  });

  final String name;
  final String formattedBalance;
  final bool isPrivate;
  final String pocketType;
  final String? subtitle;
  final String? usdEquivalent;
  final bool pluangExpired;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final isPluang = pocketType == 'investment_pluang';
    final isManualInvestment = pocketType == 'investment_manual';

    final IconData icon;
    final Color iconBg;
    final Color iconFg;

    if (isPluang && pluangExpired) {
      icon = Icons.warning_amber_rounded;
      iconBg = colors.bgWarning;
      iconFg = colors.textWarning;
    } else if (isPluang) {
      icon = Icons.sync_lock_rounded;
      iconBg = colors.bgAccent;
      iconFg = colors.income;
    } else if (isManualInvestment) {
      icon = Icons.trending_up_rounded;
      iconBg = colors.bgTransfer;
      iconFg = colors.transfer;
    } else {
      icon = Icons.account_balance_wallet_outlined;
      iconBg = colors.surfaceSubtle;
      iconFg = colors.textPrimary;
    }

    final borderColor = selected
        ? colors.brandAccent
        : (isPluang && pluangExpired
            ? colors.warning.withValues(alpha: 0.55)
            : colors.border);

    final bgColor = selected
        ? Color.alphaBlend(
            colors.bgAccent.withValues(alpha: 0.35),
            colors.surface,
          )
        : colors.surface;

    return KasaCard(
      padding: const EdgeInsets.all(KasaSpacing.lg),
      radius: KasaRadii.md,
      color: bgColor,
      borderColor: borderColor,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(KasaRadii.sm),
            ),
            child: Icon(icon, size: 20, color: iconFg),
          ),
          const SizedBox(width: KasaSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KasaTypography.rowTitle.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (isPluang) ...[
                      const SizedBox(width: KasaSpacing.sm),
                      _PocketBadge(
                        label: pluangExpired ? 'Expired' : 'Pluang',
                        background:
                            pluangExpired ? colors.bgWarning : colors.bgAccent,
                        foreground:
                            pluangExpired ? colors.textWarning : colors.income,
                      ),
                    ] else if (isManualInvestment) ...[
                      const SizedBox(width: KasaSpacing.sm),
                      _PocketBadge(
                        label: 'Manual',
                        background: colors.bgTransfer,
                        foreground: colors.transfer,
                      ),
                    ],
                  ],
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: KasaSpacing.xs / 2),
                  Text(
                    subtitle!,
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
                formattedBalance,
                isPrivate: isPrivate,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KasaTypography.pocketBalance.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              if (usdEquivalent != null && usdEquivalent!.isNotEmpty) ...[
                const SizedBox(height: KasaSpacing.xs / 2),
                PrivacyMaskedText(
                  usdEquivalent!,
                  isPrivate: isPrivate,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  maskText: '••••',
                  style: KasaTypography.timestamp.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _PocketBadge extends StatelessWidget {
  const _PocketBadge({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: KasaSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(KasaRadii.pill),
      ),
      child: Text(
        label,
        style: KasaTypography.statusLabel.copyWith(
          fontSize: 10,
          color: foreground,
        ),
      ),
    );
  }
}
