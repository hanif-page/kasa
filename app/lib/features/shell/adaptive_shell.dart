import 'package:flutter/material.dart';
import 'package:kasa_app/app/kasa_controller.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/features/analytics/analytics_screen.dart';
import 'package:kasa_app/features/pockets/pockets_screen.dart';
import 'package:kasa_app/features/quick_entry/quick_entry_sheet.dart';
import 'package:kasa_app/features/settings/settings_screen.dart';
import 'package:kasa_app/features/transactions/transactions_screen.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

class _NavDestination {
  const _NavDestination({
    required this.tab,
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });

  final KasaTab tab;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

const List<_NavDestination> _destinations = [
  _NavDestination(
    tab: KasaTab.pockets,
    label: 'Pockets',
    icon: Icons.account_balance_wallet_outlined,
    selectedIcon: Icons.account_balance_wallet_rounded,
  ),
  _NavDestination(
    tab: KasaTab.transactions,
    label: 'Transactions',
    icon: Icons.receipt_long_outlined,
    selectedIcon: Icons.receipt_long_rounded,
  ),
  _NavDestination(
    tab: KasaTab.analytics,
    label: 'Analytics',
    icon: Icons.pie_chart_outline_rounded,
    selectedIcon: Icons.pie_chart_rounded,
  ),
  _NavDestination(
    tab: KasaTab.settings,
    label: 'Settings',
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings_rounded,
  ),
];

/// Adaptive navigation shell rendering:
/// - Phone (`<= 767`): compact top bar + `BottomNavBar` + FAB `+`
/// - Tablet (`768..1199`): `NavigationRail`
/// - Desktop (`>= 1200`): `SidebarNav` (248px width matching Figma `2:643`)
class AdaptiveShell extends StatelessWidget {
  const AdaptiveShell({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = KasaScope.of(context);
    final colors = KasaColors.of(context);
    final activeIndex = _destinations.indexWhere(
      (d) => d.tab == controller.activeTab,
    );
    final safeIndex = activeIndex < 0 ? 0 : activeIndex;

    final body = IndexedStack(
      index: safeIndex,
      children: const [
        PocketsScreen(),
        TransactionsScreen(),
        AnalyticsScreen(),
        SettingsScreen(),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;

        if (KasaBreakpoints.isPhone(width)) {
          return _PhoneShell(
            controller: controller,
            colors: colors,
            selectedIndex: safeIndex,
            body: body,
          );
        }

        if (KasaBreakpoints.isTablet(width)) {
          return _TabletShell(
            controller: controller,
            colors: colors,
            selectedIndex: safeIndex,
            body: body,
          );
        }

        return _DesktopShell(
          controller: controller,
          colors: colors,
          selectedIndex: safeIndex,
          body: body,
        );
      },
    );
  }
}

class _PhoneShell extends StatelessWidget {
  const _PhoneShell({
    required this.controller,
    required this.colors,
    required this.selectedIndex,
    required this.body,
  });

  final KasaController controller;
  final KasaColors colors;
  final int selectedIndex;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeLabel = _destinations[selectedIndex].label;

    return Scaffold(
      key: const Key('shell_phone'),
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: KasaSpacing.lg,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: colors.border),
        ),
        title: Row(
          children: [
            const KasaBrandMark(size: 24),
            const SizedBox(width: KasaSpacing.sm),
            Expanded(
              child: Text(
                activeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KasaTypography.pocketBalance.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        actions: [
          SyncStatusPill(
            status: controller.syncStatus,
            onTap: controller.syncNow,
          ),
          const SizedBox(width: KasaSpacing.xs),
          PrivacyToggleButton(
            isPrivate: controller.privacyMode,
            onPressed: controller.togglePrivacyMode,
            compact: true,
          ),
          IconButton(
            key: const Key('shell_theme_toggle'),
            tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
            onPressed: () => controller.toggleThemeMode(
              currentBrightness: Theme.of(context).brightness,
            ),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              size: 19,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(width: KasaSpacing.xs),
        ],
      ),
      body: body,
      floatingActionButton: FloatingActionButton(
        key: const Key('shell_add_fab'),
        tooltip: 'Add transaction',
        backgroundColor: colors.brandPrimary,
        foregroundColor: colors.brandOnPrimary,
        elevation: 0,
        shape: const CircleBorder(),
        onPressed: () => showQuickEntrySheet(context),
        child: const Icon(Icons.add_rounded, size: 26),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.border, width: 1)),
        ),
        child: NavigationBar(
          key: const Key('shell_bottom_nav'),
          backgroundColor: colors.surface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          selectedIndex: selectedIndex,
          indicatorColor: colors.bgAccent,
          onDestinationSelected: (index) =>
              controller.setTab(_destinations[index].tab),
          destinations: _destinations
              .map(
                (d) => NavigationDestination(
                  icon: Icon(d.icon, color: colors.textSecondary),
                  selectedIcon: Icon(d.selectedIcon, color: colors.income),
                  label: d.label,
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _TabletShell extends StatelessWidget {
  const _TabletShell({
    required this.controller,
    required this.colors,
    required this.selectedIndex,
    required this.body,
  });

  final KasaController controller;
  final KasaColors colors;
  final int selectedIndex;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      key: const Key('shell_tablet'),
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: Row(
          children: [
            NavigationRail(
              key: const Key('shell_nav_rail'),
              backgroundColor: colors.surface,
              minWidth: 92,
              selectedIndex: selectedIndex,
              labelType: NavigationRailLabelType.all,
              indicatorColor: colors.bgAccent,
              onDestinationSelected: (index) =>
                  controller.setTab(_destinations[index].tab),
              leading: Padding(
                padding: const EdgeInsets.only(
                  top: KasaSpacing.md,
                  bottom: KasaSpacing.lg,
                ),
                child: Column(
                  children: [
                    const KasaBrandMark(size: 30),
                    const SizedBox(height: KasaSpacing.lg),
                    Tooltip(
                      message: 'Add transaction',
                      child: FilledButton(
                        key: const Key('shell_add_rail_button'),
                        onPressed: () => showQuickEntrySheet(context),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          padding: EdgeInsets.zero,
                          shape: RoundedRectangleBorder(
                            borderRadius: KasaRadii.smAll,
                          ),
                        ),
                        child: const Icon(Icons.add_rounded, size: 22),
                      ),
                    ),
                  ],
                ),
              ),
              trailing: Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: KasaSpacing.md),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PrivacyToggleButton(
                          isPrivate: controller.privacyMode,
                          onPressed: controller.togglePrivacyMode,
                          compact: true,
                        ),
                        const SizedBox(height: KasaSpacing.xs),
                        IconButton(
                          key: const Key('shell_theme_toggle'),
                          tooltip: isDark
                              ? 'Switch to light mode'
                              : 'Switch to dark mode',
                          onPressed: () => controller.toggleThemeMode(
                            currentBrightness: Theme.of(context).brightness,
                          ),
                          icon: Icon(
                            isDark
                                ? Icons.light_mode_outlined
                                : Icons.dark_mode_outlined,
                            size: 20,
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: KasaSpacing.xs),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: KasaSpacing.xs,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SyncStatusPill(
                              status: controller.syncStatus,
                              onTap: controller.syncNow,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              destinations: _destinations
                  .map(
                    (d) => NavigationRailDestination(
                      icon: Icon(d.icon, color: colors.textSecondary),
                      selectedIcon: Icon(d.selectedIcon, color: colors.income),
                      label: Text(d.label),
                    ),
                  )
                  .toList(),
            ),
            VerticalDivider(width: 1, thickness: 1, color: colors.border),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

class _DesktopShell extends StatelessWidget {
  const _DesktopShell({
    required this.controller,
    required this.colors,
    required this.selectedIndex,
    required this.body,
  });

  final KasaController controller;
  final KasaColors colors;
  final int selectedIndex;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = controller.currentUser;

    return Scaffold(
      key: const Key('shell_desktop'),
      backgroundColor: colors.canvas,
      body: Row(
        children: [
          Container(
            key: const Key('shell_sidebar_nav'),
            width: KasaSpacing.sidebarWidth,
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(
                right: BorderSide(color: colors.border, width: 1),
              ),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(KasaSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KasaSpacing.sm,
                        vertical: KasaSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          const KasaBrandMark(size: 28),
                          const SizedBox(width: KasaSpacing.md),
                          Text(
                            'Kasa',
                            style: KasaTypography.sectionTitle.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: KasaSpacing.xl),
                    FilledButton.icon(
                      key: const Key('shell_add_desktop_button'),
                      onPressed: () => showQuickEntrySheet(context),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          vertical: KasaSpacing.md,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: KasaRadii.smAll,
                        ),
                      ),
                    ),
                    const SizedBox(height: KasaSpacing.xl),
                    for (var i = 0; i < _destinations.length; i++) ...[
                      _SidebarNavItem(
                        destination: _destinations[i],
                        selected: i == selectedIndex,
                        colors: colors,
                        onTap: () => controller.setTab(_destinations[i].tab),
                      ),
                      const SizedBox(height: KasaSpacing.xs),
                    ],
                    const Spacer(),
                    Divider(color: colors.border, height: 1),
                    const SizedBox(height: KasaSpacing.md),
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: SyncStatusPill(
                              status: controller.syncStatus,
                              onTap: controller.syncNow,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const Key('shell_theme_toggle'),
                          tooltip: isDark
                              ? 'Switch to light mode'
                              : 'Switch to dark mode',
                          onPressed: () => controller.toggleThemeMode(
                            currentBrightness: Theme.of(context).brightness,
                          ),
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            isDark
                                ? Icons.light_mode_outlined
                                : Icons.dark_mode_outlined,
                            size: 18,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: KasaSpacing.sm),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: PrivacyToggleButton(
                        isPrivate: controller.privacyMode,
                        onPressed: controller.togglePrivacyMode,
                      ),
                    ),
                    if (user != null) ...[
                      const SizedBox(height: KasaSpacing.md),
                      Container(
                        padding: const EdgeInsets.all(KasaSpacing.md),
                        decoration: BoxDecoration(
                          color: colors.surfaceSubtle,
                          borderRadius: KasaRadii.smAll,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KasaTypography.rowTitle.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              user.email,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: KasaTypography.timestamp.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _SidebarNavItem extends StatelessWidget {
  const _SidebarNavItem({
    required this.destination,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final _NavDestination destination;
  final bool selected;
  final KasaColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? colors.bgAccent : Colors.transparent,
      borderRadius: KasaRadii.smAll,
      child: InkWell(
        onTap: onTap,
        borderRadius: KasaRadii.smAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: KasaSpacing.md,
            vertical: KasaSpacing.md - 2,
          ),
          child: Row(
            children: [
              Icon(
                selected ? destination.selectedIcon : destination.icon,
                size: 20,
                color: selected ? colors.income : colors.textSecondary,
              ),
              const SizedBox(width: KasaSpacing.md),
              Expanded(
                child: Text(
                  destination.label,
                  style: KasaTypography.rowTitle.copyWith(
                    color: selected ? colors.income : colors.textPrimary,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
