import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kasa_app/app/kasa_controller.dart';
import 'package:kasa_app/app/kasa_scope.dart';
import 'package:kasa_app/core/cycle.dart';
import 'package:kasa_app/core/money.dart';
import 'package:kasa_app/data/repositories/analytics_repository.dart';
import 'package:kasa_app/data/repositories/category_repository.dart';
import 'package:kasa_app/features/pockets/pocket_dialogs.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

/// Core Analytics Dashboard driven strictly by local Drift streams.
///
/// Contains exclusively:
/// - KPI Strip (Total Income, Total Expense, Net Cashflow — transfers excluded)
/// - Chart 1: Income vs. Expense Cashflow Trend (last 6 cycles)
/// - Chart 2: Category Breakdown (Donut + ranked horizontal bars)
///
/// Respects Privacy Mode by masking all amounts and replacing charts with a
/// clean privacy placeholder.
class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  static const int _trendCycleCount = 6;
  static final DateFormat _shortDateFmt = DateFormat('d MMM yyyy');
  static final DateFormat _shortMonthFmt = DateFormat('MMM');

  String _categoryKind = CategoryKinds.expense;
  int _touchedPieIndex = -1;

  Future<void> _selectTimeframe(
    BuildContext context,
    KasaController controller,
    TimeframePreset preset,
  ) async {
    if (preset == TimeframePreset.customRange) {
      final now = DateTime.now();
      final existing = controller.customDateRange;
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        initialDateRange: existing != null
            ? DateTimeRange(
                start: existing.start.toLocal(),
                end: existing.end.subtract(const Duration(days: 1)).toLocal(),
              )
            : DateTimeRange(
                start: now.subtract(const Duration(days: 29)),
                end: now,
              ),
      );
      if (picked == null) {
        return;
      }
      final startUtc = DateTime.utc(
        picked.start.year,
        picked.start.month,
        picked.start.day,
      );
      final endExclusiveUtc = DateTime.utc(
        picked.end.year,
        picked.end.month,
        picked.end.day,
      ).add(const Duration(days: 1));
      controller.setTimeframe(
        TimeframePreset.customRange,
        customRange: DateRange(start: startUtc, end: endExclusiveUtc),
      );
      return;
    }

    controller.setTimeframe(preset);
  }

  String _activeRangeLabel(KasaController controller) {
    final preset = controller.timeframePreset;
    if (preset == TimeframePreset.allTime) {
      return 'All recorded dates';
    }
    final range = controller.activeDateRange();
    if (range == null) {
      return '';
    }
    final start = range.start.toLocal();
    final endInclusive = range.end.subtract(const Duration(days: 1)).toLocal();
    return '${_shortDateFmt.format(start)} – ${_shortDateFmt.format(endInclusive)}';
  }

  @override
  Widget build(BuildContext context) {
    final controller = KasaScope.of(context);
    final colors = KasaColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    final userId = controller.userId;

    if (userId == null) {
      return const SizedBox.shrink();
    }

    final currencyCode = controller.currentUser?.baseCurrency ?? 'IDR';
    final cycleStartDay = controller.currentUser?.cycleStartDay ?? 1;
    final dateRange = controller.timeframePreset == TimeframePreset.allTime
        ? null
        : controller.activeDateRange();
    final isPrivate = controller.privacyMode;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 960;
        final horizontalPadding =
            constraints.maxWidth >= KasaBreakpoints.phoneMax
                ? KasaSpacing.lg
                : KasaSpacing.md;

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
                  _buildHeader(
                    context: context,
                    controller: controller,
                    colors: colors,
                    textTheme: textTheme,
                  ),
                  const SizedBox(height: KasaSpacing.md),
                  _buildTimeframeBar(
                    context: context,
                    controller: controller,
                    colors: colors,
                  ),
                  const SizedBox(height: KasaSpacing.md),
                  StreamBuilder<CashflowKpi>(
                    stream: controller.analytics.watchKpis(
                      userId,
                      dateRange: dateRange,
                    ),
                    builder: (context, snapshot) {
                      final kpi = snapshot.data ??
                          const CashflowKpi(
                            totalIncomeMinor: 0,
                            totalExpenseMinor: 0,
                            netCashflowMinor: 0,
                          );
                      return _KpiStrip(
                        kpi: kpi,
                        currencyCode: currencyCode,
                        isPrivate: isPrivate,
                        isWide: constraints.maxWidth >= 680,
                      );
                    },
                  ),
                  const SizedBox(height: KasaSpacing.md),
                  if (isWide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 11,
                          child: _buildCashflowTrendCard(
                            controller: controller,
                            userId: userId,
                            cycleStartDay: cycleStartDay,
                            currencyCode: currencyCode,
                            isPrivate: isPrivate,
                            colors: colors,
                            textTheme: textTheme,
                          ),
                        ),
                        const SizedBox(width: KasaSpacing.md),
                        Expanded(
                          flex: 10,
                          child: _buildCategoryBreakdownCard(
                            controller: controller,
                            userId: userId,
                            dateRange: dateRange,
                            currencyCode: currencyCode,
                            isPrivate: isPrivate,
                            colors: colors,
                            textTheme: textTheme,
                          ),
                        ),
                      ],
                    )
                  else ...[
                    _buildCashflowTrendCard(
                      controller: controller,
                      userId: userId,
                      cycleStartDay: cycleStartDay,
                      currencyCode: currencyCode,
                      isPrivate: isPrivate,
                      colors: colors,
                      textTheme: textTheme,
                    ),
                    const SizedBox(height: KasaSpacing.md),
                    _buildCategoryBreakdownCard(
                      controller: controller,
                      userId: userId,
                      dateRange: dateRange,
                      currencyCode: currencyCode,
                      isPrivate: isPrivate,
                      colors: colors,
                      textTheme: textTheme,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader({
    required BuildContext context,
    required KasaController controller,
    required KasaColors colors,
    required TextTheme textTheme,
  }) {
    final rangeLabel = _activeRangeLabel(controller);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: KasaSpacing.sm,
      runSpacing: KasaSpacing.xs,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Analytics',
              style: textTheme.headlineSmall?.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  rangeLabel,
                  style: KasaTypography.tabular(
                    (textTheme.bodySmall ?? const TextStyle()).copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: KasaSpacing.xs),
                Text(
                  '· Transfers excluded',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
        if (controller.privacyMode)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: KasaSpacing.sm,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: colors.surfaceSubtle,
              borderRadius: BorderRadius.circular(KasaRadii.pill),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.visibility_off_outlined,
                  size: 14,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Privacy Mode ON',
                  style: textTheme.labelSmall?.copyWith(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildTimeframeBar({
    required BuildContext context,
    required KasaController controller,
    required KasaColors colors,
  }) {
    final presets = <(TimeframePreset, String)>[
      (TimeframePreset.activeCycle, 'Active Cycle'),
      (TimeframePreset.allTime, 'All-Time'),
      (TimeframePreset.last30Days, 'Last 30 Days'),
      (TimeframePreset.customRange, 'Custom Range'),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < presets.length; i++) ...[
            if (i > 0) const SizedBox(width: KasaSpacing.xs),
            ChoiceChip(
              label: Text(presets[i].$2),
              selected: controller.timeframePreset == presets[i].$1,
              onSelected: (_) {
                unawaited(_selectTimeframe(context, controller, presets[i].$1));
              },
              selectedColor: colors.brandPrimary,
              backgroundColor: colors.surface,
              side: BorderSide(
                color: controller.timeframePreset == presets[i].$1
                    ? colors.brandPrimary
                    : colors.border,
              ),
              labelStyle: TextStyle(
                color: controller.timeframePreset == presets[i].$1
                    ? colors.brandOnPrimary
                    : colors.textSecondary,
                fontWeight: FontWeight.w500,
                fontSize: 13,
              ),
              showCheckmark: false,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCashflowTrendCard({
    required KasaController controller,
    required String userId,
    required int cycleStartDay,
    required String currencyCode,
    required bool isPrivate,
    required KasaColors colors,
    required TextTheme textTheme,
  }) {
    return KasaCard(
      padding: const EdgeInsets.all(KasaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: KasaSpacing.sm,
            runSpacing: KasaSpacing.xs,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Income vs. Expense',
                    style: textTheme.titleMedium?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Last $_trendCycleCount cycles · Transfers excluded',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _LegendDot(color: colors.income, label: 'Income'),
                  const SizedBox(width: KasaSpacing.sm),
                  _LegendDot(color: colors.expense, label: 'Expense'),
                ],
              ),
            ],
          ),
          const SizedBox(height: KasaSpacing.lg),
          if (isPrivate)
            const _PrivacyChartPlaceholder()
          else
            StreamBuilder<List<CashflowTrendPoint>>(
              stream: controller.analytics.watchCashflowTrend(
                userId,
                cycleStartDay: cycleStartDay,
                periodCount: _trendCycleCount,
              ),
              builder: (context, snapshot) {
                final points = snapshot.data ?? const <CashflowTrendPoint>[];
                var hasAnyValue = false;
                var maxMinor = 0;
                for (final point in points) {
                  if (point.incomeMinor > 0 || point.expenseMinor > 0) {
                    hasAnyValue = true;
                  }
                  if (point.incomeMinor > maxMinor) {
                    maxMinor = point.incomeMinor;
                  }
                  if (point.expenseMinor > maxMinor) {
                    maxMinor = point.expenseMinor;
                  }
                }

                if (!hasAnyValue) {
                  return const _EmptyChartState(
                    icon: Icons.bar_chart_rounded,
                    title: 'No cashflow data yet',
                    message:
                        'Log income or expense entries to compare cycles over time.',
                  );
                }

                final rawMax = maxMinor == 0 ? 1 : maxMinor;
                // Keep headroom cleanly using integer arithmetic before converting
                // at the fl_chart coordinate boundary.
                final paddedMaxMinor = rawMax + (rawMax ~/ 5) + 1;
                final maxY = paddedMaxMinor.toDouble();
                final gridInterval = (maxY / 4).clamp(1.0, double.infinity);

                return SizedBox(
                  height: 260,
                  child: BarChart(
                    BarChartData(
                      alignment: BarChartAlignment.spaceAround,
                      maxY: maxY,
                      minY: 0,
                      groupsSpace: 14,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: gridInterval,
                        getDrawingHorizontalLine: (_) => FlLine(
                          color: colors.border,
                          strokeWidth: 1,
                        ),
                      ),
                      borderData: FlBorderData(
                        show: true,
                        border: Border(
                          bottom: BorderSide(color: colors.border, width: 1),
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 58,
                            interval: gridInterval,
                            getTitlesWidget: (value, meta) {
                              if (value < 0 || value > maxY) {
                                return const SizedBox.shrink();
                              }
                              final label = _compactMinorLabel(
                                value.round(),
                                currencyCode,
                              );
                              return SideTitleWidget(
                                axisSide: meta.axisSide,
                                space: 8,
                                child: Text(
                                  label,
                                  style: KasaTypography.tabular(
                                    (textTheme.labelSmall ?? const TextStyle())
                                        .copyWith(color: colors.textMuted),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            },
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 28,
                            getTitlesWidget: (value, meta) {
                              final idx = value.toInt();
                              if (idx < 0 || idx >= points.length) {
                                return const SizedBox.shrink();
                              }
                              final monthLabel = _shortMonthFmt
                                  .format(points[idx].periodStart.toLocal());
                              return SideTitleWidget(
                                axisSide: meta.axisSide,
                                space: 8,
                                child: Text(
                                  monthLabel,
                                  style: KasaTypography.tabular(
                                    (textTheme.labelSmall ?? const TextStyle())
                                        .copyWith(
                                      color: colors.textSecondary,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barTouchData: BarTouchData(
                        enabled: true,
                        touchTooltipData: BarTouchTooltipData(
                          tooltipRoundedRadius: KasaRadii.md,
                          getTooltipColor: (_) => colors.brandPrimary,
                          getTooltipItem: (group, groupIndex, rod, rodIndex) {
                            final point = points[groupIndex];
                            final isIncome = rodIndex == 0;
                            final amountMinor = isIncome
                                ? point.incomeMinor
                                : point.expenseMinor;
                            final monthLabel = _shortMonthFmt
                                .format(point.periodStart.toLocal());
                            final kindLabel = isIncome ? 'Income' : 'Expense';
                            final formatted = MoneyFormat.format(
                              amountMinor,
                              currencyCode: currencyCode,
                            );
                            return BarTooltipItem(
                              '$monthLabel · $kindLabel\n$formatted',
                              KasaTypography.tabular(
                                (textTheme.labelSmall ?? const TextStyle())
                                    .copyWith(
                                  color: colors.brandOnPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      barGroups: List<BarChartGroupData>.generate(
                        points.length,
                        (index) {
                          final point = points[index];
                          return BarChartGroupData(
                            x: index,
                            barsSpace: 4,
                            barRods: [
                              BarChartRodData(
                                toY: point.incomeMinor.toDouble(),
                                color: colors.income,
                                width: 10,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(4),
                                ),
                              ),
                              BarChartRodData(
                                toY: point.expenseMinor.toDouble(),
                                color: colors.expense,
                                width: 10,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(4),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildCategoryBreakdownCard({
    required KasaController controller,
    required String userId,
    required DateRange? dateRange,
    required String currencyCode,
    required bool isPrivate,
    required KasaColors colors,
    required TextTheme textTheme,
  }) {
    return KasaCard(
      padding: const EdgeInsets.all(KasaSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: KasaSpacing.sm,
            runSpacing: KasaSpacing.sm,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Category Breakdown',
                    style: textTheme.titleMedium?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _categoryKind == CategoryKinds.expense
                        ? 'Top spending categories'
                        : 'Top income categories',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
              SizedBox(
                width: 196,
                child: SegmentedSwitch<String>(
                  selected: _categoryKind,
                  onChanged: (next) {
                    setState(() {
                      _categoryKind = next;
                      _touchedPieIndex = -1;
                    });
                  },
                  options: const [
                    SegmentedOption(
                      value: CategoryKinds.expense,
                      label: 'Expense',
                    ),
                    SegmentedOption(
                      value: CategoryKinds.income,
                      label: 'Income',
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KasaSpacing.lg),
          if (isPrivate)
            const _PrivacyChartPlaceholder()
          else
            StreamBuilder<List<CategoryBreakdownItem>>(
              stream: controller.analytics.watchCategoryBreakdown(
                userId,
                kind: _categoryKind,
                dateRange: dateRange,
              ),
              builder: (context, snapshot) {
                final items = snapshot.data ?? const <CategoryBreakdownItem>[];
                var grandTotalMinor = 0;
                for (final item in items) {
                  grandTotalMinor += item.totalMinor;
                }

                if (items.isEmpty || grandTotalMinor <= 0) {
                  return _EmptyChartState(
                    icon: Icons.donut_large_outlined,
                    title: 'No categories to display',
                    message: _categoryKind == CategoryKinds.expense
                        ? 'Add expense categories and log transactions to see spending breakdown.'
                        : 'Add income categories and log transactions to see income sources.',
                  );
                }

                final palette = _chartPalette(colors);
                final resolvedColors = List<Color>.generate(
                  items.length,
                  (i) => parseCategoryColorHex(
                    items[i].colorHex,
                    palette[i % palette.length],
                  ),
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 200,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          PieChart(
                            PieChartData(
                              centerSpaceRadius: 56,
                              sectionsSpace: 2,
                              startDegreeOffset: -90,
                              pieTouchData: PieTouchData(
                                enabled: true,
                                touchCallback: (event, response) {
                                  if (!event.isInterestedForInteractions ||
                                      response == null ||
                                      response.touchedSection == null) {
                                    if (_touchedPieIndex != -1) {
                                      setState(() => _touchedPieIndex = -1);
                                    }
                                    return;
                                  }
                                  final idx = response
                                      .touchedSection!.touchedSectionIndex;
                                  if (idx != _touchedPieIndex) {
                                    setState(() => _touchedPieIndex = idx);
                                  }
                                },
                              ),
                              sections: List<PieChartSectionData>.generate(
                                items.length,
                                (i) {
                                  final item = items[i];
                                  final isTouched = i == _touchedPieIndex;
                                  return PieChartSectionData(
                                    value: item.totalMinor.toDouble(),
                                    color: resolvedColors[i],
                                    radius: isTouched ? 38 : 30,
                                    showTitle: false,
                                  );
                                },
                              ),
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _touchedPieIndex >= 0 &&
                                        _touchedPieIndex < items.length
                                    ? items[_touchedPieIndex].name
                                    : 'Total',
                                style: textTheme.labelSmall?.copyWith(
                                  color: colors.textMuted,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              PrivacyMaskedText(
                                MoneyFormat.format(
                                  _touchedPieIndex >= 0 &&
                                          _touchedPieIndex < items.length
                                      ? items[_touchedPieIndex].totalMinor
                                      : grandTotalMinor,
                                  currencyCode: currencyCode,
                                ),
                                isPrivate: isPrivate,
                                style: KasaTypography.tabular(
                                  (textTheme.bodyMedium ?? const TextStyle())
                                      .copyWith(
                                    color: colors.textPrimary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: KasaSpacing.md),
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const SizedBox(height: KasaSpacing.sm),
                      _RankedCategoryRow(
                        item: items[i],
                        grandTotalMinor: grandTotalMinor,
                        color: resolvedColors[i],
                        currencyCode: currencyCode,
                        isPrivate: isPrivate,
                      ),
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  List<Color> _chartPalette(KasaColors colors) => [
        colors.brandAccent,
        colors.transfer,
        colors.warning,
        colors.expense,
        colors.income,
        colors.textSecondary,
        colors.brandPrimary,
      ];

  /// Formats integer minor units concisely for Y-axis tick labels.
  String _compactMinorLabel(int amountMinor, String currencyCode) {
    final code = currencyCode.trim().toUpperCase();
    final isNeg = amountMinor < 0;
    final absVal = amountMinor.abs();
    final sign = isNeg ? '-' : '';

    if (code == 'USD') {
      final wholeDollars = absVal ~/ 100;
      if (wholeDollars >= 1000000) {
        return '$sign\$${wholeDollars ~/ 1000000}M';
      }
      if (wholeDollars >= 1000) {
        return '$sign\$${wholeDollars ~/ 1000}K';
      }
      return '$sign\$$wholeDollars';
    }

    if (absVal >= 1000000000) {
      final whole = absVal ~/ 1000000000;
      final tenth = (absVal % 1000000000) ~/ 100000000;
      return tenth > 0 ? '$sign$whole.${tenth}B' : '$sign${whole}B';
    }
    if (absVal >= 1000000) {
      final whole = absVal ~/ 1000000;
      final tenth = (absVal % 1000000) ~/ 100000;
      return tenth > 0 ? '$sign$whole.${tenth}M' : '$sign${whole}M';
    }
    if (absVal >= 1000) {
      return '$sign${absVal ~/ 1000}K';
    }
    return '$sign$absVal';
  }
}

class _KpiStrip extends StatelessWidget {
  const _KpiStrip({
    required this.kpi,
    required this.currencyCode,
    required this.isPrivate,
    required this.isWide,
  });

  final CashflowKpi kpi;
  final String currencyCode;
  final bool isPrivate;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final cards = [
      _KpiCard(
        label: 'Total Income',
        amountMinor: kpi.totalIncomeMinor,
        currencyCode: currencyCode,
        isPrivate: isPrivate,
        accentColor: colors.income,
        icon: Icons.south_west_rounded,
      ),
      _KpiCard(
        label: 'Total Expense',
        amountMinor: kpi.totalExpenseMinor,
        currencyCode: currencyCode,
        isPrivate: isPrivate,
        accentColor: colors.expense,
        icon: Icons.north_east_rounded,
      ),
      _KpiCard(
        label: 'Net Cashflow',
        amountMinor: kpi.netCashflowMinor,
        currencyCode: currencyCode,
        isPrivate: isPrivate,
        accentColor: kpi.netCashflowMinor >= 0 ? colors.income : colors.expense,
        icon: Icons.account_balance_wallet_outlined,
        signed: true,
      ),
    ];

    if (isWide) {
      return Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: KasaSpacing.sm),
            Expanded(child: cards[i]),
          ],
        ],
      );
    }

    return Column(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(height: KasaSpacing.xs),
          cards[i],
        ],
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.amountMinor,
    required this.currencyCode,
    required this.isPrivate,
    required this.accentColor,
    required this.icon,
    this.signed = false,
  });

  final String label;
  final int amountMinor;
  final String currencyCode;
  final bool isPrivate;
  final Color accentColor;
  final IconData icon;
  final bool signed;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return KasaCard(
      padding: const EdgeInsets.all(KasaSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: KasaSpacing.xs),
              Icon(icon, size: 16, color: accentColor),
            ],
          ),
          const SizedBox(height: KasaSpacing.xs),
          PrivacyMaskedText(
            MoneyFormat.format(
              amountMinor,
              currencyCode: currencyCode,
              signed: signed,
            ),
            isPrivate: isPrivate,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: KasaTypography.tabular(
              (textTheme.titleLarge ?? const TextStyle()).copyWith(
                color: isPrivate ? colors.textPrimary : accentColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            'Transfers excluded',
            style: textTheme.labelSmall?.copyWith(
              color: colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _RankedCategoryRow extends StatelessWidget {
  const _RankedCategoryRow({
    required this.item,
    required this.grandTotalMinor,
    required this.color,
    required this.currencyCode,
    required this.isPrivate,
  });

  final CategoryBreakdownItem item;
  final int grandTotalMinor;
  final Color color;
  final String currencyCode;
  final bool isPrivate;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final textTheme = Theme.of(context).textTheme;
    // Compute exact integer basis points (0..10000) before final bar factor.
    final basisPoints =
        grandTotalMinor > 0 ? (item.totalMinor * 10000) ~/ grandTotalMinor : 0;
    final wholePct = basisPoints ~/ 100;
    final barFactor = (basisPoints.clamp(0, 10000)) / 10000;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: KasaSpacing.xs),
            Expanded(
              child: Text(
                item.name,
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: KasaSpacing.xs),
            PrivacyMaskedText(
              '$wholePct%',
              isPrivate: isPrivate,
              maskText: '••%',
              style: KasaTypography.tabular(
                (textTheme.labelSmall ?? const TextStyle()).copyWith(
                  color: colors.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: KasaSpacing.sm),
            PrivacyMaskedText(
              MoneyFormat.format(item.totalMinor, currencyCode: currencyCode),
              isPrivate: isPrivate,
              style: KasaTypography.tabular(
                (textTheme.bodySmall ?? const TextStyle()).copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(KasaRadii.pill),
          child: Container(
            height: 6,
            color: colors.surfaceSubtle,
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: barFactor,
              child: Container(color: color),
            ),
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
        ),
      ],
    );
  }
}

class _PrivacyChartPlaceholder extends StatelessWidget {
  const _PrivacyChartPlaceholder();

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Container(
      height: 200,
      width: double.infinity,
      padding: const EdgeInsets.all(KasaSpacing.lg),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(KasaRadii.md),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.visibility_off_outlined,
            size: 28,
            color: colors.textMuted,
          ),
          const SizedBox(height: KasaSpacing.sm),
          Text(
            'Charts hidden in Privacy Mode',
            style: textTheme.bodyMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            'Turn off Privacy Mode to view cashflow trends and category totals.',
            style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _EmptyChartState extends StatelessWidget {
  const _EmptyChartState({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Container(
      height: 200,
      width: double.infinity,
      padding: const EdgeInsets.all(KasaSpacing.lg),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(KasaRadii.md),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 28, color: colors.textMuted),
          const SizedBox(height: KasaSpacing.sm),
          Text(
            title,
            style: textTheme.bodyMedium?.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            message,
            style: textTheme.bodySmall?.copyWith(color: colors.textSecondary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
