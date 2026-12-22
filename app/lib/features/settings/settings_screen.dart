import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kasa_app/app/kasa_controller.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/data/sync/sync_service.dart';
import 'package:kasa_app/features/pockets/pocket_dialogs.dart';
import 'package:kasa_app/features/settings/cycle_start_day_dialog.dart';
import 'package:kasa_app/features/settings/pluang_consent_dialog.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

/// Settings Hub & Pluang Control Center.
///
/// Adapts from a single vertical stack on Phone to a 2-column control center
/// on Tablet and Desktop (`>= 960px`).
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const _SettingsBody();
}

class _SettingsBody extends StatefulWidget {
  const _SettingsBody();

  @override
  State<_SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<_SettingsBody> {
  static final DateFormat _timestampFmt = DateFormat('d MMM yyyy, HH:mm');

  String? _pluangFeedback;
  bool _pluangFeedbackIsError = false;
  bool _pluangBusy = false;

  String? _syncFeedback;
  bool _syncFeedbackIsError = false;
  bool _syncBusy = false;

  Future<void> _editDisplayName(
    BuildContext context,
    KasaController controller,
  ) async {
    final user = controller.currentUser;
    if (user == null) {
      return;
    }

    final saved = await showDialog<String>(
      context: context,
      builder: (_) => _DisplayNameDialog(initialName: user.displayName),
    );

    if (saved == null || saved == user.displayName) {
      return;
    }

    await controller.settings.updateUserSettings(user.id, displayName: saved);
    unawaited(controller.syncNow());
  }

  Future<void> _updateBaseCurrency(
    KasaController controller,
    String currency,
  ) async {
    final user = controller.currentUser;
    if (user == null || user.baseCurrency == currency) {
      return;
    }
    await controller.settings.updateUserSettings(
      user.id,
      baseCurrency: currency,
    );
    unawaited(controller.syncNow());
  }

  Future<void> _editCycleStartDay(
    BuildContext context,
    KasaController controller,
  ) async {
    final user = controller.currentUser;
    if (user == null) {
      return;
    }
    final picked = await showCycleStartDayDialog(context, user.cycleStartDay);
    if (picked == null || picked == user.cycleStartDay) {
      return;
    }
    await controller.settings.updateUserSettings(
      user.id,
      cycleStartDay: picked,
    );
    unawaited(controller.syncNow());
  }

  Future<void> _handleTogglePluang(
    BuildContext context,
    KasaController controller,
    bool nextEnabled,
  ) async {
    if (_pluangBusy) {
      return;
    }

    if (nextEnabled) {
      final consented = await showPluangConsentDialog(context);
      if (!consented) {
        return;
      }
    } else {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Disable Pluang Sync?'),
          content: const Text(
            'Disabling Pluang Investment Sync will revoke your stored OAuth tokens '
            'and switch all investment pockets back to manual editing mode. '
            'Your existing local balances will remain intact.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep enabled'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Disable & revoke'),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        return;
      }
    }

    setState(() {
      _pluangBusy = true;
      _pluangFeedback = null;
      _pluangFeedbackIsError = false;
    });
    try {
      await controller.togglePluang(nextEnabled);
      if (!mounted) {
        return;
      }
      setState(() {
        _pluangFeedback = nextEnabled
            ? 'Pluang Sync enabled. Connect your account to begin read-only portfolio sync.'
            : 'Pluang Sync disabled. Tokens revoked and pockets switched to manual mode.';
        _pluangFeedbackIsError = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _pluangFeedback = 'Could not update Pluang Sync: $error';
        _pluangFeedbackIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _pluangBusy = false);
      }
    }
  }

  Future<void> _handleReconnectPluang(
    BuildContext context,
    KasaController controller,
  ) async {
    if (_pluangBusy) {
      return;
    }

    setState(() {
      _pluangBusy = true;
      _pluangFeedback = null;
      _pluangFeedbackIsError = false;
    });

    try {
      final authUrl = await controller.startPluangConnect();
      if (!mounted) {
        return;
      }
      if (authUrl == null || authUrl.isEmpty) {
        setState(() {
          _pluangFeedback =
              'Unable to start Pluang authorization. Ensure the backend server is reachable.';
          _pluangFeedbackIsError = true;
        });
        return;
      }
      setState(() {
        _pluangFeedback =
            'Authorization URL ready. Complete read-only OAuth in your browser, then refresh status.';
        _pluangFeedbackIsError = false;
      });
      if (!context.mounted) {
        return;
      }
      await _showAuthorizationUrlDialog(context, controller, authUrl);
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _pluangFeedback = 'Pluang connect failed: $error';
        _pluangFeedbackIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _pluangBusy = false);
      }
    }
  }

  Future<void> _showAuthorizationUrlDialog(
    BuildContext context,
    KasaController controller,
    String authUrl,
  ) async {
    var copied = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final colors = KasaColors.of(dialogContext);
          return AlertDialog(
            title: const Text('Complete Pluang Authorization'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Open this read-only OAuth link in your browser to authorize '
                    'Kasa (portfolio:read market:read). Once done, refresh status below.',
                    style: Theme.of(dialogContext)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: colors.textSecondary),
                  ),
                  const SizedBox(height: KasaSpacing.sm),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(KasaSpacing.sm),
                    decoration: BoxDecoration(
                      color: colors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(KasaRadii.md),
                      border: Border.all(color: colors.border),
                    ),
                    child: SelectableText(
                      authUrl,
                      style: KasaTypography.tabular(
                        (Theme.of(dialogContext).textTheme.bodySmall ??
                                const TextStyle())
                            .copyWith(color: colors.textPrimary),
                      ),
                    ),
                  ),
                  if (copied) ...[
                    const SizedBox(height: KasaSpacing.xs),
                    Text(
                      'Link copied to clipboard.',
                      style: Theme.of(dialogContext)
                          .textTheme
                          .labelSmall
                          ?.copyWith(color: colors.income),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: authUrl));
                  setDialogState(() => copied = true);
                },
                child: const Text('Copy URL'),
              ),
              FilledButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  unawaited(controller.refreshPluangStatus());
                },
                child: const Text('Refresh status'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _handleSyncPluangNow(KasaController controller) async {
    if (_pluangBusy) {
      return;
    }

    setState(() {
      _pluangBusy = true;
      _pluangFeedback = null;
      _pluangFeedbackIsError = false;
    });
    try {
      await controller.syncPluangNow();
      if (!mounted) {
        return;
      }
      final status = controller.pluangStatus;
      setState(() {
        if (status == 'expired') {
          _pluangFeedback =
              'Pluang session expired. Cached offline balance remains visible — reconnect to resume sync.';
          _pluangFeedbackIsError = true;
        } else if (status == 'connected') {
          _pluangFeedback = 'Pluang portfolio synced.';
          _pluangFeedbackIsError = false;
        } else {
          _pluangFeedback = 'Pluang status: $status';
          _pluangFeedbackIsError = false;
        }
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _pluangFeedback = 'Pluang sync failed: $error';
        _pluangFeedbackIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _pluangBusy = false);
      }
    }
  }

  Future<void> _handleManualSync(KasaController controller) async {
    if (_syncBusy) {
      return;
    }
    setState(() {
      _syncBusy = true;
      _syncFeedback = null;
      _syncFeedbackIsError = false;
    });
    final result = await controller.syncNow();
    if (!mounted) {
      return;
    }
    setState(() {
      _syncBusy = false;
      switch (result.status) {
        case SyncStatus.synced:
          _syncFeedback =
              'Synced (${result.pushedCount} pushed, ${result.pulledCount} pulled).';
          _syncFeedbackIsError = false;
        case SyncStatus.offline:
          _syncFeedback =
              'Offline — local changes stay safely queued in SQLite.';
          _syncFeedbackIsError = false;
        case SyncStatus.error:
          _syncFeedback = result.errorMessage ?? 'Sync failed.';
          _syncFeedbackIsError = true;
        case SyncStatus.syncing:
          _syncFeedback = 'Sync in progress…';
          _syncFeedbackIsError = false;
      }
    });
  }

  Future<void> _confirmSignOut(
    BuildContext context,
    KasaController controller,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out of Kasa?'),
        content: const Text(
          'Your synced cloud data stays intact. Sign back in anytime with your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = KasaScope.of(context);
    final colors = KasaColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final user = controller.currentUser;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 960;
        final horizontalPadding =
            constraints.maxWidth >= KasaBreakpoints.phoneMax
                ? KasaSpacing.lg
                : KasaSpacing.md;

        final profileCard = _buildProfileCard(
          context: context,
          controller: controller,
          colors: colors,
          textTheme: textTheme,
          displayName: user?.displayName ?? 'Personal Account',
          email: user?.email ?? '',
          baseCurrency: user?.baseCurrency ?? 'IDR',
          cycleStartDay: user?.cycleStartDay ?? 1,
        );

        final appearanceCard = _buildAppearanceAndPrivacyCard(
          controller: controller,
          colors: colors,
          textTheme: textTheme,
        );

        final pluangCard = _buildPluangCard(
          context: context,
          controller: controller,
          colors: colors,
          textTheme: textTheme,
        );

        final syncAccountCard = _buildSyncAndAccountCard(
          context: context,
          controller: controller,
          colors: colors,
          textTheme: textTheme,
        );

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            horizontalPadding,
            KasaSpacing.md,
            horizontalPadding,
            KasaSpacing.xl + 72,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1200),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Settings',
                    style: textTheme.headlineSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Preferences, privacy controls, Pluang integration, and local sync.',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: KasaSpacing.md),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              profileCard,
                              const SizedBox(height: KasaSpacing.md),
                              appearanceCard,
                            ],
                          ),
                        ),
                        const SizedBox(width: KasaSpacing.md),
                        Expanded(
                          child: Column(
                            children: [
                              pluangCard,
                              const SizedBox(height: KasaSpacing.md),
                              syncAccountCard,
                            ],
                          ),
                        ),
                      ],
                    )
                  else ...[
                    profileCard,
                    const SizedBox(height: KasaSpacing.md),
                    appearanceCard,
                    const SizedBox(height: KasaSpacing.md),
                    pluangCard,
                    const SizedBox(height: KasaSpacing.md),
                    syncAccountCard,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildProfileCard({
    required BuildContext context,
    required KasaController controller,
    required KasaColors colors,
    required TextTheme textTheme,
    required String displayName,
    required String email,
    required String baseCurrency,
    required int cycleStartDay,
  }) {
    return KasaCard(
      padding: const EdgeInsets.all(KasaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(
            icon: Icons.person_outline_rounded,
            title: 'Profile & Preferences',
            subtitle: 'Personal single-user workspace',
            colors: colors,
          ),
          const SizedBox(height: KasaSpacing.md),
          _SettingsRow(
            title: displayName,
            subtitle: email.isEmpty ? 'Display name' : email,
            trailing: OutlinedButton(
              onPressed: controller.currentUser == null
                  ? null
                  : () => unawaited(_editDisplayName(context, controller)),
              child: const Text('Edit'),
            ),
          ),
          Divider(height: KasaSpacing.lg, color: colors.border),
          _SettingsRow(
            title: 'Base currency',
            subtitle: baseCurrency == 'USD'
                ? 'US Dollar (2 decimal cents)'
                : 'Indonesian Rupiah (whole units)',
            trailing: SizedBox(
              width: 148,
              child: SegmentedSwitch<String>(
                selected: baseCurrency == 'USD' ? 'USD' : 'IDR',
                onChanged: (next) =>
                    unawaited(_updateBaseCurrency(controller, next)),
                options: const [
                  SegmentedOption(value: 'IDR', label: 'IDR'),
                  SegmentedOption(value: 'USD', label: 'USD'),
                ],
              ),
            ),
          ),
          Divider(height: KasaSpacing.lg, color: colors.border),
          _SettingsRow(
            title: 'Monthly cycle start day',
            subtitle: 'Safely clamped to days 1–28 across all months',
            trailing: OutlinedButton(
              onPressed: controller.currentUser == null
                  ? null
                  : () => unawaited(_editCycleStartDay(context, controller)),
              child: Text(
                'Day $cycleStartDay',
                style: KasaTypography.tabular(
                  (textTheme.labelLarge ?? const TextStyle()),
                ),
              ),
            ),
          ),
          Divider(height: KasaSpacing.lg, color: colors.border),
          _SettingsRow(
            title: 'Categories',
            subtitle:
                'Create, edit, or delete your custom income & expense categories',
            trailing: OutlinedButton.icon(
              onPressed: () => unawaited(showManageCategoriesDialog(context)),
              icon: const Icon(Icons.category_outlined, size: 16),
              label: const Text('Manage'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppearanceAndPrivacyCard({
    required KasaController controller,
    required KasaColors colors,
    required TextTheme textTheme,
  }) {
    return KasaCard(
      padding: const EdgeInsets.all(KasaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(
            icon: Icons.shield_outlined,
            title: 'Appearance & Privacy',
            subtitle: 'Display theme, masking, and device lock',
            colors: colors,
          ),
          const SizedBox(height: KasaSpacing.md),
          Text(
            'Theme mode',
            style: textTheme.bodyMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: KasaSpacing.xs),
          SegmentedSwitch<ThemeMode>(
            selected: controller.themeMode,
            onChanged: controller.setThemeMode,
            options: const [
              SegmentedOption(
                value: ThemeMode.light,
                label: 'Light',
                icon: Icons.light_mode_outlined,
              ),
              SegmentedOption(
                value: ThemeMode.dark,
                label: 'Dark',
                icon: Icons.dark_mode_outlined,
              ),
              SegmentedOption(
                value: ThemeMode.system,
                label: 'System',
                icon: Icons.brightness_auto_outlined,
              ),
            ],
          ),
          Divider(height: KasaSpacing.lg, color: colors.border),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Privacy Mode',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              'Mask balances, amounts, and charts as ••••••••',
              style: textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            value: controller.privacyMode,
            onChanged: (_) => controller.togglePrivacyMode(),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Start web sessions with Privacy Mode ON',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              'Automatically masks numbers when opening Kasa on the web',
              style: textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            value: controller.webStartPrivate,
            onChanged: controller.setWebStartPrivate,
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              'Mobile App Lock',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              kIsWeb
                  ? 'Biometric/PIN lock applies on iOS & Android apps.'
                  : 'Require Face ID, fingerprint, or device PIN on launch',
              style: textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            value: controller.appLockEnabled,
            onChanged: controller.setAppLockEnabled,
          ),
        ],
      ),
    );
  }

  Widget _buildPluangCard({
    required BuildContext context,
    required KasaController controller,
    required KasaColors colors,
    required TextTheme textTheme,
  }) {
    final enabled = controller.pluangEnabled;
    final status = controller.pluangStatus;

    return KasaCard(
      padding: const EdgeInsets.all(KasaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(
            icon: Icons.show_chart_rounded,
            title: 'Pluang Investment Sync',
            subtitle: 'Optional read-only MCP OAuth integration',
            colors: colors,
          ),
          const SizedBox(height: KasaSpacing.sm),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(
              enabled ? 'Auto-sync enabled' : 'Manual mode (default)',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              enabled
                  ? 'Pluang-synced pockets are read-only. Manual investments stay editable.'
                  : 'Full manual add/edit/delete on all investment pockets. Zero OAuth tokens stored.',
              style: textTheme.bodySmall?.copyWith(
                color: colors.textSecondary,
              ),
            ),
            value: enabled,
            onChanged: _pluangBusy
                ? null
                : (next) =>
                    unawaited(_handleTogglePluang(context, controller, next)),
          ),
          const SizedBox(height: KasaSpacing.sm),
          PluangStatusBanner(
            enabled: enabled,
            status: status,
            lastSyncedAt: controller.pluangLastSyncedAt,
            onEnable: _pluangBusy
                ? null
                : () =>
                    unawaited(_handleTogglePluang(context, controller, true)),
            onReconnect: _pluangBusy
                ? null
                : () => unawaited(_handleReconnectPluang(context, controller)),
            onSyncNow: _pluangBusy
                ? null
                : () => unawaited(_handleSyncPluangNow(controller)),
          ),
          if (_pluangFeedback != null) ...[
            const SizedBox(height: KasaSpacing.sm),
            _InlineFeedbackBanner(
              message: _pluangFeedback!,
              isError: _pluangFeedbackIsError,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSyncAndAccountCard({
    required BuildContext context,
    required KasaController controller,
    required KasaColors colors,
    required TextTheme textTheme,
  }) {
    final lastSynced = controller.lastSyncedAt;
    final lastSyncedText = lastSynced == null
        ? 'Not synced yet'
        : _timestampFmt.format(lastSynced.toLocal());

    return KasaCard(
      padding: const EdgeInsets.all(KasaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(
            icon: Icons.cloud_sync_outlined,
            title: 'Sync & Account',
            subtitle: 'Local-first SQLite with silent background sync',
            colors: colors,
          ),
          const SizedBox(height: KasaSpacing.md),
          Row(
            children: [
              SyncStatusPill(
                status: controller.syncStatus,
                onTap: () => unawaited(_handleManualSync(controller)),
              ),
              const SizedBox(width: KasaSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Last synced',
                      style: textTheme.labelSmall?.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                    Text(
                      lastSyncedText,
                      style: KasaTypography.tabular(
                        (textTheme.bodySmall ?? const TextStyle()).copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_syncFeedback != null) ...[
            const SizedBox(height: KasaSpacing.sm),
            _InlineFeedbackBanner(
              message: _syncFeedback!,
              isError: _syncFeedbackIsError,
            ),
          ],
          const SizedBox(height: KasaSpacing.md),
          Wrap(
            spacing: KasaSpacing.sm,
            runSpacing: KasaSpacing.sm,
            children: [
              FilledButton.icon(
                onPressed: _syncBusy
                    ? null
                    : () => unawaited(_handleManualSync(controller)),
                icon: const Icon(Icons.sync_rounded, size: 18),
                label: Text(_syncBusy ? 'Syncing…' : 'Sync Now'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    unawaited(_confirmSignOut(context, controller)),
                icon: Icon(
                  Icons.logout_rounded,
                  size: 18,
                  color: colors.expense,
                ),
                label: Text(
                  'Sign Out',
                  style: TextStyle(color: colors.expense),
                ),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: colors.expense.withAlpha(90)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.colors,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final KasaColors colors;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: colors.surfaceSubtle,
            borderRadius: BorderRadius.circular(KasaRadii.md),
            border: Border.all(color: colors.border),
          ),
          child: Icon(icon, size: 18, color: colors.textPrimary),
        ),
        const SizedBox(width: KasaSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.titleMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w500,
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
        const SizedBox(width: KasaSpacing.sm),
        trailing,
      ],
    );
  }
}

class _DisplayNameDialog extends StatefulWidget {
  const _DisplayNameDialog({required this.initialName});

  final String initialName;

  @override
  State<_DisplayNameDialog> createState() => _DisplayNameDialogState();
}

class _DisplayNameDialogState extends State<_DisplayNameDialog> {
  late final TextEditingController _textController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _textController = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _submit() {
    final trimmed = _textController.text.trim();
    if (trimmed.isEmpty) {
      setState(() => _errorText = 'Display name cannot be empty.');
      return;
    }
    Navigator.of(context).pop(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit display name'),
      content: TextField(
        controller: _textController,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          labelText: 'Display name',
          errorText: _errorText,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _InlineFeedbackBanner extends StatelessWidget {
  const _InlineFeedbackBanner({
    required this.message,
    required this.isError,
  });

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final bgColor = isError ? colors.bgWarning : colors.surfaceSubtle;
    final fgColor = isError ? colors.textWarning : colors.textSecondary;
    final borderColor = isError ? colors.warning : colors.border;

    return Container(
      padding: const EdgeInsets.all(KasaSpacing.sm),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(KasaRadii.md),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
            size: 16,
            color: fgColor,
          ),
          const SizedBox(width: KasaSpacing.xs),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: fgColor,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
