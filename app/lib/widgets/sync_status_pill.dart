import 'package:flutter/material.dart';

import 'package:kasa_app/data/sync/sync_service.dart';
import 'package:kasa_app/theme/theme.dart';

/// Compact background sync indicator pill. Never blocks interaction.
class SyncStatusPill extends StatelessWidget {
  const SyncStatusPill({
    super.key,
    required this.status,
    this.onTap,
  });

  final SyncStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final _SyncVisual visual = switch (status) {
      SyncStatus.synced => _SyncVisual(
          label: 'Synced',
          icon: Icons.check_circle_outline_rounded,
          background: colors.bgAccent,
          foreground: colors.income,
          border: colors.brandAccent.withValues(alpha: 0.35),
        ),
      SyncStatus.syncing => _SyncVisual(
          label: 'Syncing',
          icon: Icons.sync_rounded,
          background: colors.bgTransfer,
          foreground: colors.transfer,
          border: colors.transfer.withValues(alpha: 0.35),
        ),
      SyncStatus.offline => _SyncVisual(
          label: 'Offline',
          icon: Icons.cloud_off_rounded,
          background: colors.surfaceSubtle,
          foreground: colors.textSecondary,
          border: colors.border,
        ),
      SyncStatus.error => _SyncVisual(
          label: 'Sync error',
          icon: Icons.error_outline_rounded,
          background: colors.bgWarning,
          foreground: colors.textWarning,
          border: colors.warning.withValues(alpha: 0.45),
        ),
    };

    return Semantics(
      label: 'Sync status: ${visual.label}',
      button: onTap != null,
      child: Material(
        color: visual.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KasaRadii.pill),
          side: BorderSide(color: visual.border, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(KasaRadii.pill),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KasaSpacing.sm + 2,
              vertical: KasaSpacing.xs + 1,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(visual.icon, size: 13, color: visual.foreground),
                const SizedBox(width: KasaSpacing.xs),
                Text(
                  visual.label,
                  style: KasaTypography.statusLabel.copyWith(
                    color: visual.foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SyncVisual {
  const _SyncVisual({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.border,
  });

  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final Color border;
}
