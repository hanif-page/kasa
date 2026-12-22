import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kasa_app/app/kasa_controller.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/core/money.dart';
import 'package:kasa_app/data/database/app_database.dart';
import 'package:kasa_app/data/repositories/kasa_exceptions.dart';
import 'package:kasa_app/data/repositories/pocket_repository.dart';
import 'package:kasa_app/data/repositories/transaction_repository.dart';
import 'package:kasa_app/features/pockets/onboarding_guide_card.dart';
import 'package:kasa_app/features/pockets/pocket_detail_screen.dart';
import 'package:kasa_app/features/pockets/pocket_dialogs.dart';
import 'package:kasa_app/features/quick_entry/quick_entry_sheet.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

/// Home / Overview & Grouped Pockets screen reading exclusively from local
/// Drift SQLite streams (zero network loading spinners).
///
/// Adapts between single-column navigation on Phone (`< 768`) and split
/// master-detail layout on Tablet & Desktop (`>= 768`).
class PocketsScreen extends StatelessWidget {
  const PocketsScreen({super.key});

  Future<void> _deleteGroup(
    BuildContext context,
    PocketGroupWithPockets groupItem,
  ) async {
    final colors = KasaColors.of(context);
    final count = groupItem.pockets.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete pocket group?'),
        content: Text(
          count > 0
              ? '“${groupItem.group.name}” and its $count pocket${count == 1 ? '' : 's'} will be removed and synced across your devices.'
              : '“${groupItem.group.name}” will be removed and synced across your devices.',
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
    if (confirmed != true || !context.mounted) return;

    final controller = KasaScope.read(context);
    final userId = controller.userId;
    if (userId == null) return;

    try {
      await controller.pockets.softDeleteGroup(
        userId: userId,
        groupId: groupItem.group.id,
      );
      unawaited(controller.syncNow());
    } on KasaException catch (err) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err.message)),
        );
      }
    }
  }

  Future<void> _handleReconnectPluang(BuildContext context) async {
    final controller = KasaScope.read(context);
    final url = await controller.startPluangConnect();
    if (!context.mounted) return;
    if (url != null && url.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Open Pluang authorization link in Settings to finish reconnecting.',
          ),
          action: SnackBarAction(
            label: 'Settings',
            onPressed: () => controller.setTab(KasaTab.settings),
          ),
        ),
      );
    } else {
      controller.setTab(KasaTab.settings);
    }
  }

  Future<void> _handleSyncPluang(BuildContext context) async {
    final controller = KasaScope.read(context);
    await controller.syncPluangNow();
  }

  @override
  Widget build(BuildContext context) {
    final controller = KasaScope.of(context);
    final colors = KasaColors.of(context);
    final userId = controller.userId ?? '';
    final baseCurrency = controller.currentUser?.baseCurrency ?? 'IDR';

    return StreamBuilder<List<PocketGroupWithPockets>>(
      stream: controller.pockets.watchGroupedPockets(userId),
      builder: (context, groupsSnapshot) {
        final groups = groupsSnapshot.data ?? const <PocketGroupWithPockets>[];

        return StreamBuilder<bool>(
          stream: controller.pockets.watchNeedsOnboarding(userId),
          builder: (context, onboardingSnapshot) {
            final needsOnboarding = onboardingSnapshot.data ?? false;

            return StreamBuilder<List<CategoryRecord>>(
              stream: controller.categories.watchCategories(userId),
              builder: (context, categoriesSnapshot) {
                final hasCategories =
                    (categoriesSnapshot.data?.isNotEmpty) ?? false;

                return StreamBuilder<List<TransactionListItem>>(
                  stream: controller.transactions.watchTransactions(userId),
                  builder: (context, txsSnapshot) {
                    final hasTransactions =
                        (txsSnapshot.data?.isNotEmpty) ?? false;
                    final hasPockets = groups.any((g) => g.pockets.isNotEmpty);

                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final isPhone =
                            KasaBreakpoints.isPhone(constraints.maxWidth);

                        final masterContent = _buildMasterColumn(
                          context: context,
                          controller: controller,
                          groups: groups,
                          baseCurrency: baseCurrency,
                          needsOnboarding: needsOnboarding,
                          hasPockets: hasPockets,
                          hasCategories: hasCategories,
                          hasTransactions: hasTransactions,
                          isPhone: isPhone,
                        );

                        if (isPhone) {
                          return ColoredBox(
                            color: colors.canvas,
                            child: masterContent,
                          );
                        }

                        final selectedId = controller.selectedPocketId;
                        final effectiveSelectedId = _resolveSelectedPocketId(
                          groups,
                          selectedId,
                        );

                        return ColoredBox(
                          color: colors.canvas,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: constraints.maxWidth >= 1100 ? 440 : 380,
                                child: masterContent,
                              ),
                              VerticalDivider(
                                width: 1,
                                thickness: 1,
                                color: colors.border,
                              ),
                              Expanded(
                                child: effectiveSelectedId != null
                                    ? PocketDetailView(
                                        key: ValueKey(effectiveSelectedId),
                                        pocketId: effectiveSelectedId,
                                        embedded: true,
                                        onClose: () =>
                                            controller.selectPocket(null),
                                      )
                                    : _EmptyDetailPane(
                                        hasPockets: hasPockets,
                                        onCreatePocket: () =>
                                            showCreateOrEditPocketDialog(
                                                context),
                                      ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  String? _resolveSelectedPocketId(
    List<PocketGroupWithPockets> groups,
    String? selectedId,
  ) {
    if (selectedId != null) {
      for (final g in groups) {
        for (final p in g.pockets) {
          if (p.pocket.id == selectedId) {
            return selectedId;
          }
        }
      }
    }
    return null;
  }

  bool _isInvestmentGroup(PocketGroupWithPockets groupItem) {
    if (groupItem.group.name.toLowerCase().contains('invest')) {
      return true;
    }
    return groupItem.pockets.any(
      (p) =>
          p.pocket.pocketType == PocketTypes.investmentManual ||
          p.pocket.pocketType == PocketTypes.investmentPluang,
    );
  }

  Widget _buildMasterColumn({
    required BuildContext context,
    required KasaController controller,
    required List<PocketGroupWithPockets> groups,
    required String baseCurrency,
    required bool needsOnboarding,
    required bool hasPockets,
    required bool hasCategories,
    required bool hasTransactions,
    required bool isPhone,
  }) {
    final colors = KasaColors.of(context);
    final totalsByCurrency = <String, int>{};
    var totalPocketCount = 0;

    for (final group in groups) {
      for (final item in group.pockets) {
        totalPocketCount++;
        final code = item.pocket.currencyCode;
        totalsByCurrency[code] =
            (totalsByCurrency[code] ?? 0) + item.balanceMinor;
      }
    }

    final baseTotalMinor = totalsByCurrency[baseCurrency] ?? 0;
    final extraCurrencies = totalsByCurrency.entries
        .where((e) => e.key != baseCurrency)
        .toList(growable: false);

    final hasInvestmentGroup = groups.any(_isInvestmentGroup);
    final isPluangExpired =
        controller.pluangEnabled && controller.pluangStatus == 'expired';

    final pluangBanner = PluangStatusBanner(
      enabled: controller.pluangEnabled,
      status: controller.pluangStatus,
      lastSyncedAt: controller.pluangLastSyncedAt,
      onEnable: () => controller.setTab(KasaTab.settings),
      onReconnect: () => _handleReconnectPluang(context),
      onSyncNow: () => _handleSyncPluang(context),
    );

    return ListView(
      padding: EdgeInsets.fromLTRB(
        isPhone ? 16 : 20,
        16,
        isPhone ? 16 : 20,
        isPhone ? 96 : 24,
      ),
      children: [
        _HeroNetBalanceCard(
          baseCurrency: baseCurrency,
          totalMinor: baseTotalMinor,
          extraCurrencies: extraCurrencies,
          pocketCount: totalPocketCount,
          isPrivate: controller.privacyMode,
          onAddExpense: () =>
              showQuickEntrySheet(context, initialMode: 'expense'),
          onAddIncome: () =>
              showQuickEntrySheet(context, initialMode: 'income'),
          onTransfer: () =>
              showQuickEntrySheet(context, initialMode: 'transfer'),
          onManageCategories: () => showManageCategoriesDialog(context),
        ),
        if (needsOnboarding) ...[
          const SizedBox(height: 16),
          OnboardingGuideCard(
            hasPockets: hasPockets,
            hasCategories: hasCategories,
            hasTransactions: hasTransactions,
            onAddPocket: () => showCreateOrEditPocketDialog(context),
            onManageCategories: () => showManageCategoriesDialog(context),
            onLogTransaction: () => showQuickEntrySheet(context),
          ),
        ],
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              'Pocket Groups',
              style: KasaTypography.sectionTitle.copyWith(
                color: colors.textPrimary,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  onPressed: () => showCreateGroupDialog(context),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.create_new_folder_outlined, size: 16),
                  label: const Text('Group'),
                ),
                const SizedBox(width: 4),
                FilledButton.icon(
                  onPressed: () => showCreateOrEditPocketDialog(context),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Pocket'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (groups.isEmpty)
          KasaCard(
            padding: const EdgeInsets.all(24),
            color: colors.surface,
            borderColor: colors.border,
            child: Column(
              children: [
                Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 36,
                  color: colors.textMuted,
                ),
                const SizedBox(height: 12),
                Text(
                  'No pockets yet',
                  style: KasaTypography.pocketBalance.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Create your first pocket group and account to track balances locally.',
                  textAlign: TextAlign.center,
                  style: KasaTypography.timestamp.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () => showCreateOrEditPocketDialog(context),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Create Pocket'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => showManualInvestmentDialog(context),
                      icon: const Icon(Icons.trending_up_rounded, size: 18),
                      label: const Text('Add Investment'),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          for (final groupItem in groups) ...[
            _PocketGroupSection(
              groupItem: groupItem,
              baseCurrency: baseCurrency,
              isPrivate: controller.privacyMode,
              isInvestmentGroup: _isInvestmentGroup(groupItem),
              pluangBanner: _isInvestmentGroup(groupItem) ? pluangBanner : null,
              isPluangEnabled: controller.pluangEnabled,
              isPluangExpired: isPluangExpired,
              selectedPocketId: isPhone ? null : controller.selectedPocketId,
              onSelectPocket: (pocketId) {
                if (isPhone) {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PocketDetailScreen(pocketId: pocketId),
                    ),
                  );
                } else {
                  controller.selectPocket(pocketId);
                }
              },
              onAddPocket: () => showCreateOrEditPocketDialog(
                context,
                groupId: groupItem.group.id,
              ),
              onAddInvestment: () => showManualInvestmentDialog(context),
              onRenameGroup: () => showCreateGroupDialog(
                context,
                editingGroup: groupItem.group,
              ),
              onDeleteGroup: () => _deleteGroup(context, groupItem),
            ),
            const SizedBox(height: 16),
          ],
        if (!hasInvestmentGroup) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                'Investments',
                style: KasaTypography.pocketBalance.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              TextButton.icon(
                onPressed: () => showManualInvestmentDialog(context),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Manual Investment'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          pluangBanner,
        ],
      ],
    );
  }
}

class _HeroNetBalanceCard extends StatelessWidget {
  const _HeroNetBalanceCard({
    required this.baseCurrency,
    required this.totalMinor,
    required this.extraCurrencies,
    required this.pocketCount,
    required this.isPrivate,
    required this.onAddExpense,
    required this.onAddIncome,
    required this.onTransfer,
    required this.onManageCategories,
  });

  final String baseCurrency;
  final int totalMinor;
  final List<MapEntry<String, int>> extraCurrencies;
  final int pocketCount;
  final bool isPrivate;
  final VoidCallback onAddExpense;
  final VoidCallback onAddIncome;
  final VoidCallback onTransfer;
  final VoidCallback onManageCategories;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final formattedTotal = MoneyFormat.format(
      totalMinor,
      currencyCode: baseCurrency,
    );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.brandHero,
        borderRadius: BorderRadius.circular(KasaRadii.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Total Net Balance',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KasaTypography.rowTitle.copyWith(
                    color: colors.brandHeroMuted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.brandHeroInk.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(KasaRadii.pill),
                ),
                child: Text(
                  '$pocketCount pocket${pocketCount == 1 ? '' : 's'}',
                  style: KasaTypography.tabular(
                    KasaTypography.statusLabel.copyWith(
                      color: colors.brandHeroInk,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          PrivacyMaskedText(
            formattedTotal,
            isPrivate: isPrivate,
            style: KasaTypography.displayAmount.copyWith(
              color: colors.brandHeroInk,
            ),
          ),
          if (extraCurrencies.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final entry in extraCurrencies)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colors.brandHeroInk.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(KasaRadii.pill),
                    ),
                    child: PrivacyMaskedText(
                      MoneyFormat.format(
                        entry.value,
                        currencyCode: entry.key,
                      ),
                      isPrivate: isPrivate,
                      style: KasaTypography.timestamp.copyWith(
                        color: colors.brandHeroMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _HeroActionButton(
                icon: Icons.arrow_upward_rounded,
                label: 'Expense',
                emphasized: true,
                onTap: onAddExpense,
              ),
              _HeroActionButton(
                icon: Icons.arrow_downward_rounded,
                label: 'Income',
                onTap: onAddIncome,
              ),
              _HeroActionButton(
                icon: Icons.swap_horiz_rounded,
                label: 'Transfer',
                onTap: onTransfer,
              ),
              _HeroActionButton(
                icon: Icons.category_outlined,
                label: 'Categories',
                onTap: onManageCategories,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroActionButton extends StatelessWidget {
  const _HeroActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.emphasized = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final bg = emphasized
        ? colors.brandAccent
        : colors.brandHeroInk.withValues(alpha: 0.12);
    final fg = emphasized ? colors.brandHero : colors.brandHeroInk;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(KasaRadii.pill),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KasaRadii.pill),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 4),
              Text(
                label,
                style: KasaTypography.statusLabel.copyWith(color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PocketGroupSection extends StatelessWidget {
  const _PocketGroupSection({
    required this.groupItem,
    required this.baseCurrency,
    required this.isPrivate,
    required this.isInvestmentGroup,
    required this.pluangBanner,
    required this.isPluangEnabled,
    required this.isPluangExpired,
    required this.selectedPocketId,
    required this.onSelectPocket,
    required this.onAddPocket,
    required this.onAddInvestment,
    required this.onRenameGroup,
    required this.onDeleteGroup,
  });

  final PocketGroupWithPockets groupItem;
  final String baseCurrency;
  final bool isPrivate;
  final bool isInvestmentGroup;
  final Widget? pluangBanner;
  final bool isPluangEnabled;
  final bool isPluangExpired;
  final String? selectedPocketId;
  final ValueChanged<String> onSelectPocket;
  final VoidCallback onAddPocket;
  final VoidCallback onAddInvestment;
  final VoidCallback onRenameGroup;
  final VoidCallback onDeleteGroup;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final totalsByCurrency = <String, int>{};
    for (final item in groupItem.pockets) {
      final code = item.pocket.currencyCode;
      totalsByCurrency[code] =
          (totalsByCurrency[code] ?? 0) + item.balanceMinor;
    }

    final hasBaseCurrency =
        totalsByCurrency.isEmpty || totalsByCurrency.containsKey(baseCurrency);
    final baseTotalMinor = totalsByCurrency[baseCurrency] ?? 0;
    final extraCurrencies = totalsByCurrency.entries
        .where((e) => e.key != baseCurrency)
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                groupItem.group.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KasaTypography.pocketBalance.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasBaseCurrency)
                  PrivacyMaskedText(
                    MoneyFormat.format(
                      baseTotalMinor,
                      currencyCode: baseCurrency,
                    ),
                    isPrivate: isPrivate,
                    style: KasaTypography.rowTitle.copyWith(
                      color: colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                for (final entry in extraCurrencies)
                  PrivacyMaskedText(
                    MoneyFormat.format(
                      entry.value,
                      currencyCode: entry.key,
                    ),
                    isPrivate: isPrivate,
                    style: hasBaseCurrency
                        ? KasaTypography.timestamp.copyWith(
                            color: colors.textMuted,
                            fontWeight: FontWeight.w500,
                          )
                        : KasaTypography.rowTitle.copyWith(
                            color: colors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                  ),
              ],
            ),
            PopupMenuButton<String>(
              icon: Icon(
                Icons.more_horiz_rounded,
                size: 20,
                color: colors.textSecondary,
              ),
              tooltip: 'Group options',
              onSelected: (value) {
                switch (value) {
                  case 'add_pocket':
                    onAddPocket();
                  case 'add_investment':
                    onAddInvestment();
                  case 'rename':
                    onRenameGroup();
                  case 'delete':
                    onDeleteGroup();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'add_pocket',
                  child: Text('Add Pocket'),
                ),
                if (isInvestmentGroup)
                  const PopupMenuItem(
                    value: 'add_investment',
                    child: Text('Add Manual Investment'),
                  ),
                const PopupMenuItem(
                  value: 'rename',
                  child: Text('Rename Group'),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    'Delete Group',
                    style: TextStyle(color: colors.expense),
                  ),
                ),
              ],
            ),
          ],
        ),
        if (pluangBanner != null) ...[
          const SizedBox(height: 6),
          pluangBanner!,
        ],
        const SizedBox(height: 8),
        if (groupItem.pockets.isEmpty)
          KasaCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            color: colors.surface,
            borderColor: colors.border,
            onTap: onAddPocket,
            child: Row(
              children: [
                Icon(Icons.add_rounded, size: 18, color: colors.textSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Add a pocket to ${groupItem.group.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KasaTypography.rowTitle.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          for (var i = 0; i < groupItem.pockets.length; i++) ...[
            _buildPocketCard(groupItem.pockets[i]),
            if (i < groupItem.pockets.length - 1) const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _buildPocketCard(PocketWithBalance item) {
    final pocket = item.pocket;
    final formattedBalance = MoneyFormat.format(
      item.balanceMinor,
      currencyCode: pocket.currencyCode,
    );
    final usdCents = item.latestValuation?.usdValueCents;
    final usdEquivalent = usdCents != null
        ? MoneyFormat.format(usdCents, currencyCode: 'USD')
        : null;
    final expired = pocket.pocketType == PocketTypes.investmentPluang &&
        isPluangEnabled &&
        isPluangExpired;

    String? subtitle;
    if (pocket.pocketType == PocketTypes.investmentPluang) {
      subtitle =
          isPluangEnabled ? 'Pluang Sync • Read-only' : 'Pluang • Manual';
    } else if (pocket.pocketType == PocketTypes.investmentManual) {
      subtitle = 'Manual Investment';
    }

    return PocketCard(
      name: pocket.name,
      formattedBalance: formattedBalance,
      isPrivate: isPrivate,
      pocketType: pocket.pocketType,
      subtitle: subtitle,
      usdEquivalent: usdEquivalent,
      pluangExpired: expired,
      selected: selectedPocketId == pocket.id,
      onTap: () => onSelectPocket(pocket.id),
    );
  }
}

class _EmptyDetailPane extends StatelessWidget {
  const _EmptyDetailPane({
    required this.hasPockets,
    required this.onCreatePocket,
  });

  final bool hasPockets;
  final VoidCallback onCreatePocket;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: colors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(KasaRadii.lg),
                  border: Border.all(color: colors.border),
                ),
                child: Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 26,
                  color: colors.textMuted,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                hasPockets ? 'Select a pocket' : 'Create your first pocket',
                style: KasaTypography.sectionTitle.copyWith(
                  color: colors.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                hasPockets
                    ? 'Choose any pocket on the left to view its balance, valuation snapshot, and activity.'
                    : 'Organize your accounts into groups to start logging transactions locally.',
                style: KasaTypography.rowTitle.copyWith(
                  color: colors.textSecondary,
                ),
                textAlign: TextAlign.center,
              ),
              if (!hasPockets) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: onCreatePocket,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add Pocket'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
