import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kasa_app/data/sync/sync_service.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

Widget _wrap(Widget child, {ThemeData? theme}) {
  return MaterialApp(
    theme: theme ?? KasaTheme.light(),
    home: Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  group('Theme tokens & breakpoints', () {
    test('KasaColors light & dark match verified Figma tokens', () {
      expect(KasaColors.light.canvas, const Color(0xFFF8F9FA));
      expect(KasaColors.light.surface, const Color(0xFFFFFFFF));
      expect(KasaColors.light.brandHero, const Color(0xFF102B25));
      expect(KasaColors.light.income, const Color(0xFF059669));
      expect(KasaColors.light.expense, const Color(0xFFDC2626));
      expect(KasaColors.light.transfer, const Color(0xFF2563EB));
      expect(KasaColors.light.bgWarning, const Color(0xFFFFF5E6));

      expect(KasaColors.dark.canvas, const Color(0xFF0B0D10));
      expect(KasaColors.dark.surface, const Color(0xFF13161B));
      expect(KasaColors.dark.brandHero, const Color(0xFF142720));
      expect(KasaColors.dark.income, const Color(0xFF34D399));
      expect(KasaColors.dark.expense, const Color(0xFFF87171));
      expect(KasaColors.dark.transfer, const Color(0xFF60A5FA));
      expect(KasaColors.dark.bgWarning, const Color(0xFF322716));

      final copied = KasaColors.light.copyWith(canvas: const Color(0xFF000000));
      expect(copied.canvas, const Color(0xFF000000));
      expect(copied.surface, KasaColors.light.surface);

      final lerped = KasaColors.light.lerp(KasaColors.dark, 1.0);
      expect(lerped.canvas, KasaColors.dark.canvas);
    });

    test('KasaBreakpoints classifies phone, tablet, and desktop accurately',
        () {
      expect(KasaBreakpoints.isPhone(390), isTrue);
      expect(KasaBreakpoints.isPhone(767), isTrue);
      expect(KasaBreakpoints.isPhone(768), isFalse);

      expect(KasaBreakpoints.isTablet(768), isTrue);
      expect(KasaBreakpoints.isTablet(1024), isTrue);
      expect(KasaBreakpoints.isTablet(1199), isTrue);
      expect(KasaBreakpoints.isTablet(1200), isFalse);

      expect(KasaBreakpoints.isDesktop(1200), isTrue);
      expect(KasaBreakpoints.isDesktop(1440), isTrue);
    });

    test('KasaTypography.tabular adds tabular figures without duplication', () {
      const base = TextStyle(fontSize: 16);
      final tabular = KasaTypography.tabular(base);
      expect(
          tabular.fontFeatures, contains(const FontFeature.tabularFigures()));

      final twice = KasaTypography.tabular(tabular);
      expect(
        twice.fontFeatures!.where((f) => f.feature == 'tnum').length,
        1,
      );
    });

    test('KasaTheme attaches KasaColors extension for light and dark', () {
      final light = KasaTheme.light();
      final dark = KasaTheme.dark();
      expect(light.useMaterial3, isTrue);
      expect(dark.useMaterial3, isTrue);
      expect(light.extension<KasaColors>(), KasaColors.light);
      expect(dark.extension<KasaColors>(), KasaColors.dark);
    });
  });

  group('Reusable widgets', () {
    testWidgets('PrivacyMaskedText masks and applies tabular figures',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const PrivacyMaskedText(
            'Rp1.250.000',
            isPrivate: true,
          ),
        ),
      );
      expect(find.text('••••••••'), findsOneWidget);
      expect(find.text('Rp1.250.000'), findsNothing);
      var textWidget = tester.widget<Text>(find.text('••••••••'));
      expect(
        textWidget.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );

      await tester.pumpWidget(
        _wrap(
          const PrivacyMaskedText(
            'Rp1.250.000',
            isPrivate: false,
          ),
        ),
      );
      expect(find.text('Rp1.250.000'), findsOneWidget);
      textWidget = tester.widget<Text>(find.text('Rp1.250.000'));
      expect(
        textWidget.style?.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });

    testWidgets('PrivacyToggleButton toggles in regular and compact modes',
        (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              PrivacyToggleButton(
                isPrivate: false,
                onPressed: () => tapped++,
              ),
              PrivacyToggleButton(
                isPrivate: true,
                compact: true,
                onPressed: () => tapped++,
              ),
            ],
          ),
        ),
      );
      expect(find.text('Visible'), findsOneWidget);
      await tester.tap(find.text('Visible'));
      await tester.tap(find.byIcon(Icons.visibility_off_outlined));
      expect(tapped, 2);
    });

    testWidgets('SyncStatusPill renders all 4 sync statuses', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              SyncStatusPill(
                status: SyncStatus.synced,
                onTap: () => tapped = true,
              ),
              const SyncStatusPill(status: SyncStatus.syncing),
              const SyncStatusPill(status: SyncStatus.offline),
              const SyncStatusPill(status: SyncStatus.error),
            ],
          ),
        ),
      );
      expect(find.text('Synced'), findsOneWidget);
      expect(find.text('Syncing'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Sync error'), findsOneWidget);

      await tester.tap(find.text('Synced'));
      expect(tapped, isTrue);
    });

    testWidgets('SegmentedSwitch updates selection on tap', (tester) async {
      String selected = 'expense';
      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) {
              return SegmentedSwitch<String>(
                options: const [
                  SegmentedOption(value: 'expense', label: 'Expense'),
                  SegmentedOption(value: 'income', label: 'Income'),
                  SegmentedOption(value: 'transfer', label: 'Transfer'),
                ],
                selected: selected,
                onChanged: (value) => setState(() => selected = value),
              );
            },
          ),
        ),
      );

      await tester.tap(find.text('Transfer'));
      await tester.pumpAndSettle();
      expect(selected, 'transfer');
    });

    testWidgets('KasaBrandMark and KasaCard render in dark mode',
        (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        _wrap(
          KasaCard(
            onTap: () => tapped = true,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                KasaBrandMark(size: 32, onDark: true),
                SizedBox(width: 12),
                Text('Kasa'),
              ],
            ),
          ),
          theme: KasaTheme.dark(),
        ),
      );

      expect(find.byType(KasaBrandMark), findsOneWidget);
      await tester.tap(find.text('Kasa'));
      expect(tapped, isTrue);
    });

    testWidgets('PocketCard displays badges, USD equivalent, and privacy mask',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const Column(
            children: [
              PocketCard(
                name: 'Main Bank',
                subtitle: 'Checking',
                formattedBalance: 'Rp5.000.000',
                isPrivate: false,
                selected: true,
              ),
              PocketCard(
                name: 'US Stocks',
                formattedBalance: 'Rp12.500.000',
                usdEquivalent: r'$780.00',
                pocketType: 'investment_pluang',
                pluangExpired: true,
                isPrivate: false,
              ),
              PocketCard(
                name: 'Gold Vault',
                formattedBalance: 'Rp3.000.000',
                pocketType: 'investment_manual',
                isPrivate: true,
              ),
            ],
          ),
        ),
      );

      expect(find.text('Rp5.000.000'), findsOneWidget);
      expect(find.text('Expired'), findsOneWidget);
      expect(find.text(r'$780.00'), findsOneWidget);
      expect(find.text('Manual'), findsOneWidget);
      expect(find.text('••••••••'), findsOneWidget);
      expect(find.text('Rp3.000.000'), findsNothing);
    });

    testWidgets('TransactionRow handles income, expense, transfer, wide mode',
        (tester) async {
      var edits = 0;
      var deletes = 0;
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            width: 960,
            child: Column(
              children: [
                const TransactionRow(
                  title: 'Salary',
                  subtitle: '25 Nov 2026',
                  categoryLabel: 'Income',
                  pocketLabel: 'Main Bank',
                  formattedAmount: '+Rp10.000.000',
                  txType: 'income',
                  isPrivate: false,
                ),
                TransactionRow(
                  title: 'Transfer to Savings',
                  subtitle: '26 Nov 2026',
                  pocketLabel: 'Main Bank → Savings',
                  formattedAmount: '-Rp2.000.000',
                  txType: 'transfer_out',
                  isPrivate: false,
                  wide: true,
                  onEdit: () => edits++,
                  onDelete: () => deletes++,
                ),
                const TransactionRow(
                  title: 'Coffee',
                  subtitle: '27 Nov 2026',
                  categoryLabel: 'Food',
                  pocketLabel: 'Cash',
                  formattedAmount: '-Rp35.000',
                  txType: 'expense',
                  isPrivate: true,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('↔'), findsOneWidget);
      expect(find.text('↔ Transfer'), findsOneWidget);
      expect(find.text('••••••••'), findsOneWidget);
      expect(find.text('-Rp35.000'), findsNothing);

      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      expect(edits, 1);
      expect(deletes, 1);
    });

    testWidgets('PluangStatusBanner renders off, connected, and expired states',
        (tester) async {
      var enabledTapped = false;
      var syncTapped = false;
      var reconnectTapped = false;

      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              PluangStatusBanner(
                enabled: false,
                status: 'off',
                onEnable: () => enabledTapped = true,
              ),
              PluangStatusBanner(
                enabled: true,
                status: 'connected',
                lastSyncedAt: DateTime(2026, 12, 22, 9, 30),
                onSyncNow: () => syncTapped = true,
              ),
              PluangStatusBanner(
                enabled: true,
                status: 'expired',
                lastSyncedAt: DateTime(2026, 12, 21, 8, 15),
                onReconnect: () => reconnectTapped = true,
              ),
            ],
          ),
          theme: KasaTheme.dark(),
        ),
      );

      expect(find.text('Pluang Sync Off'), findsOneWidget);
      expect(find.text('Manual mode'), findsOneWidget);
      expect(find.text('Pluang Sync Connected'), findsOneWidget);
      expect(find.text('Pluang Session Expired'), findsOneWidget);
      expect(find.text('Last synced: 22 Dec 2026, 09:30'), findsOneWidget);

      await tester.tap(find.text('Enable Pluang'));
      await tester.tap(find.text('Sync Now'));
      await tester.tap(find.text('Reconnect Pluang'));
      expect(enabledTapped, isTrue);
      expect(syncTapped, isTrue);
      expect(reconnectTapped, isTrue);
    });
  });
}
