import 'package:flutter/material.dart';
import 'package:kasa_app/theme/theme.dart';

/// Shows the explicit read-only OAuth consent disclosure before enabling
/// Pluang Investment Sync.
///
/// Returns `true` only when the user explicitly confirms read-only access.
Future<bool> showPluangConsentDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => const _PluangConsentDialog(),
  );
  return result ?? false;
}

class _PluangConsentDialog extends StatelessWidget {
  const _PluangConsentDialog();

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.bgAccent,
              borderRadius: BorderRadius.circular(KasaRadii.md),
            ),
            child: Icon(
              Icons.verified_user_outlined,
              size: 20,
              color: colors.brandAccent,
            ),
          ),
          const SizedBox(width: KasaSpacing.sm),
          const Expanded(child: Text('Enable Pluang Sync')),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Kasa connects to Pluang using official OAuth 2.1 + PKCE with '
                'strictly read-only permissions.',
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: KasaSpacing.md),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(KasaSpacing.sm),
                decoration: BoxDecoration(
                  color: colors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(KasaRadii.md),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Requested OAuth scopes',
                      style: textTheme.labelSmall?.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    const SizedBox(height: KasaSpacing.xs),
                    Wrap(
                      spacing: KasaSpacing.xs,
                      runSpacing: KasaSpacing.xs,
                      children: [
                        _ScopeChip(label: 'portfolio:read', colors: colors),
                        _ScopeChip(label: 'market:read', colors: colors),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: KasaSpacing.md),
              _ConsentPoint(
                icon: Icons.lock_outline_rounded,
                iconColor: colors.income,
                title: 'Read-only access — Kasa cannot trade or withdraw',
                subtitle:
                    'Only your portfolio valuations and market snapshots are read. '
                    'Kasa never requests write or trading scopes.',
              ),
              const SizedBox(height: KasaSpacing.sm),
              _ConsentPoint(
                icon: Icons.sync_rounded,
                iconColor: colors.transfer,
                title: 'Pluang pockets become read-only',
                subtitle:
                    'Synced US stocks, ID stocks, crypto, and cash balances lock '
                    'to prevent conflicts. Non-Pluang manual investments stay editable.',
              ),
              const SizedBox(height: KasaSpacing.sm),
              _ConsentPoint(
                icon: Icons.cloud_off_outlined,
                iconColor: colors.warning,
                title: 'Offline-safe & revocable anytime',
                subtitle:
                    'Your last synced balance stays cached if a session expires. '
                    'Disabling revokes OAuth tokens and returns pockets to manual mode.',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Enable Read-Only Sync'),
        ),
      ],
    );
  }
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({
    required this.label,
    required this.colors,
  });

  final String label;
  final KasaColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: KasaSpacing.sm,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(KasaRadii.pill),
        border: Border.all(color: colors.border),
      ),
      child: Text(
        label,
        style: KasaTypography.tabular(
          (Theme.of(context).textTheme.labelSmall ?? const TextStyle())
              .copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _ConsentPoint extends StatelessWidget {
  const _ConsentPoint({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 18, color: iconColor),
        ),
        const SizedBox(width: KasaSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
