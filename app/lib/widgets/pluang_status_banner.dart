import 'package:flutter/material.dart';

import 'package:kasa_app/theme/theme.dart';

import 'kasa_card.dart';

/// Displays live status and actions for the toggleable Pluang Investment Sync
/// module (`off/manual`, `connected`, `expired`, `not_connected`).
class PluangStatusBanner extends StatelessWidget {
  const PluangStatusBanner({
    super.key,
    required this.enabled,
    required this.status,
    this.lastSyncedAt,
    this.onEnable,
    this.onReconnect,
    this.onSyncNow,
  });

  final bool enabled;
  final String status;
  final DateTime? lastSyncedAt;
  final VoidCallback? onEnable;
  final VoidCallback? onReconnect;
  final VoidCallback? onSyncNow;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final normalized = status.trim().toLowerCase();

    final isExpired = enabled && normalized == 'expired';
    final isConnected = enabled && normalized == 'connected';
    final isOff = !enabled ||
        normalized == 'off' ||
        normalized == 'manual' ||
        normalized == 'disabled';

    final Color bg;
    final Color border;
    final Color accent;
    final IconData icon;
    final String title;
    final String badgeLabel;
    final String description;

    if (isOff) {
      bg = colors.surfaceSubtle;
      border = colors.border;
      accent = colors.textSecondary;
      icon = Icons.edit_outlined;
      title = 'Pluang Sync Off';
      badgeLabel = 'Manual mode';
      description =
          'Investment pockets are fully editable on this device with zero background API calls.';
    } else if (isExpired) {
      bg = colors.bgWarning;
      border = colors.warning.withValues(alpha: 0.6);
      accent = colors.textWarning;
      icon = Icons.warning_amber_rounded;
      title = 'Pluang Session Expired';
      badgeLabel = 'Action needed';
      description =
          'Showing your last cached offline balance. Reconnect to resume daily read-only sync.';
    } else if (isConnected) {
      bg = colors.bgAccent;
      border = colors.brandAccent.withValues(alpha: 0.45);
      accent = colors.income;
      icon = Icons.verified_user_outlined;
      title = 'Pluang Sync Connected';
      badgeLabel = 'Read-only';
      description =
          'Pluang-synced pockets update automatically. Manual investment pockets stay editable.';
    } else {
      bg = colors.surfaceSubtle;
      border = colors.border;
      accent = colors.textPrimary;
      icon = Icons.link_rounded;
      title = 'Pluang Sync Enabled';
      badgeLabel = 'Not connected';
      description =
          'Connect your read-only Pluang portfolio to cache daily valuations offline.';
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reconnectBg = isDark ? colors.warning : colors.textWarning;
    final reconnectFg = isDark ? colors.brandOnPrimary : colors.surface;

    final syncStamp =
        lastSyncedAt != null ? _formatTimestamp(lastSyncedAt!) : null;

    return KasaCard(
      color: bg,
      borderColor: border,
      radius: KasaRadii.md,
      padding: const EdgeInsets.all(KasaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: colors.surface.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(KasaRadii.sm),
                  border: Border.all(
                    color: border.withValues(alpha: 0.7),
                    width: 1,
                  ),
                ),
                child: Icon(icon, size: 18, color: accent),
              ),
              const SizedBox(width: KasaSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: KasaSpacing.sm,
                      runSpacing: KasaSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: KasaTypography.rowTitle.copyWith(
                            fontWeight: FontWeight.w600,
                            color: isExpired
                                ? colors.textWarning
                                : colors.textPrimary,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: KasaSpacing.sm,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surface.withValues(alpha: 0.75),
                            borderRadius: BorderRadius.circular(KasaRadii.pill),
                            border: Border.all(
                              color: border.withValues(alpha: 0.8),
                              width: 1,
                            ),
                          ),
                          child: Text(
                            badgeLabel,
                            style: KasaTypography.statusLabel.copyWith(
                              fontSize: 10,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: KasaSpacing.xs),
                    Text(
                      description,
                      style: KasaTypography.timestamp.copyWith(
                        color: isExpired
                            ? colors.textWarning
                            : colors.textSecondary,
                      ),
                    ),
                    if (syncStamp != null) ...[
                      const SizedBox(height: KasaSpacing.xs + 2),
                      Text(
                        'Last synced: $syncStamp',
                        style: KasaTypography.timestamp.copyWith(
                          color: isExpired
                              ? colors.textWarning
                              : colors.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (_hasActions(
            isOff: isOff,
            isExpired: isExpired,
            isConnected: isConnected,
          )) ...[
            const SizedBox(height: KasaSpacing.md),
            Wrap(
              spacing: KasaSpacing.sm,
              runSpacing: KasaSpacing.sm,
              children: [
                if (isOff && onEnable != null)
                  OutlinedButton(
                    onPressed: onEnable,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KasaSpacing.md,
                        vertical: KasaSpacing.sm,
                      ),
                    ),
                    child: const Text('Enable Pluang'),
                  ),
                if (isExpired && onReconnect != null)
                  FilledButton.icon(
                    onPressed: onReconnect,
                    style: FilledButton.styleFrom(
                      backgroundColor: reconnectBg,
                      foregroundColor: reconnectFg,
                      padding: const EdgeInsets.symmetric(
                        horizontal: KasaSpacing.md,
                        vertical: KasaSpacing.sm,
                      ),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Reconnect Pluang'),
                  ),
                if (!isOff && !isExpired && !isConnected && onReconnect != null)
                  FilledButton.icon(
                    onPressed: onReconnect,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KasaSpacing.md,
                        vertical: KasaSpacing.sm,
                      ),
                    ),
                    icon: const Icon(Icons.link_rounded, size: 16),
                    label: const Text('Connect Pluang'),
                  ),
                if (isConnected && onSyncNow != null)
                  OutlinedButton.icon(
                    onPressed: onSyncNow,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: colors.surface,
                      padding: const EdgeInsets.symmetric(
                        horizontal: KasaSpacing.md,
                        vertical: KasaSpacing.sm,
                      ),
                    ),
                    icon: Icon(Icons.sync_rounded, size: 16, color: accent),
                    label: Text(
                      'Sync Now',
                      style: KasaTypography.rowTitle.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  bool _hasActions({
    required bool isOff,
    required bool isExpired,
    required bool isConnected,
  }) {
    if (isOff) return onEnable != null;
    if (isExpired) return onReconnect != null;
    if (isConnected) return onSyncNow != null;
    return onReconnect != null;
  }

  static String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final day = local.day.toString().padLeft(2, '0');
    final month = months[local.month - 1];
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day $month ${local.year}, $hour:$minute';
  }
}
