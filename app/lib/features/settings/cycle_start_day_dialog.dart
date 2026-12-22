import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:kasa_app/core/cycle.dart';
import 'package:kasa_app/theme/theme.dart';

/// Shows a 4×7 grid picker allowing the user to select their custom monthly
/// cycle start day (`1..28`).
///
/// Days above 28 are intentionally excluded so every cycle start date exists
/// across all months, including February in non-leap and leap years.
Future<int?> showCycleStartDayDialog(
  BuildContext context,
  int currentDay,
) {
  return showDialog<int>(
    context: context,
    builder: (context) => _CycleStartDayDialog(
      initialDay: clampCycleStartDay(currentDay),
    ),
  );
}

class _CycleStartDayDialog extends StatefulWidget {
  const _CycleStartDayDialog({required this.initialDay});

  final int initialDay;

  @override
  State<_CycleStartDayDialog> createState() => _CycleStartDayDialogState();
}

class _CycleStartDayDialogState extends State<_CycleStartDayDialog> {
  static final DateFormat _rangeFmt = DateFormat('d MMM yyyy');

  late int _selectedDay;

  @override
  void initState() {
    super.initState();
    _selectedDay = clampCycleStartDay(widget.initialDay);
  }

  String _previewCycleText() {
    final cycle = computeActiveCycle(DateTime.now().toUtc(), _selectedDay);
    final startLocal = cycle.start.toLocal();
    final inclusiveEndLocal =
        cycle.end.subtract(const Duration(days: 1)).toLocal();
    return '${_rangeFmt.format(startLocal)} – ${_rangeFmt.format(inclusiveEndLocal)}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final textTheme = Theme.of(context).textTheme;

    return AlertDialog(
      title: const Text('Monthly cycle start day'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Choose which day of the month your budget cycle begins. '
                'For example, selecting 25 sets your cycle from the 25th to the 24th of the next month.',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: KasaSpacing.md),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: KasaSpacing.sm,
                  vertical: KasaSpacing.sm,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(KasaRadii.md),
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.date_range_outlined,
                      size: 16,
                      color: colors.brandAccent,
                    ),
                    const SizedBox(width: KasaSpacing.xs),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Active cycle preview',
                            style: textTheme.labelSmall?.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _previewCycleText(),
                            style: KasaTypography.tabular(
                              (textTheme.bodySmall ?? const TextStyle())
                                  .copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: KasaSpacing.md),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var row = 0; row < 4; row++) ...[
                    if (row > 0) const SizedBox(height: KasaSpacing.xs),
                    Row(
                      children: [
                        for (var col = 0; col < 7; col++) ...[
                          if (col > 0) const SizedBox(width: KasaSpacing.xs),
                          Expanded(
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: _DayCell(
                                day: row * 7 + col + 1,
                                selected: (row * 7 + col + 1) == _selectedDay,
                                colors: colors,
                                textTheme: textTheme,
                                onTap: () => setState(
                                  () => _selectedDay = row * 7 + col + 1,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              ),
              const SizedBox(height: KasaSpacing.md),
              Container(
                padding: const EdgeInsets.all(KasaSpacing.sm),
                decoration: BoxDecoration(
                  color: colors.bgAccent,
                  borderRadius: BorderRadius.circular(KasaRadii.md),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: colors.income,
                    ),
                    const SizedBox(width: KasaSpacing.xs),
                    Expanded(
                      child: Text(
                        'Days are limited to 1–28 and safely clamped in shorter '
                        'months (such as February 28/29) so cycles never skip or overflow.',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_selectedDay),
          child: const Text('Save day'),
        ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.selected,
    required this.colors,
    required this.textTheme,
    required this.onTap,
  });

  final int day;
  final bool selected;
  final KasaColors colors;
  final TextTheme textTheme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? colors.brandPrimary : colors.surface,
      borderRadius: BorderRadius.circular(KasaRadii.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KasaRadii.md),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(KasaRadii.md),
            border: Border.all(
              color: selected ? colors.brandPrimary : colors.border,
            ),
          ),
          child: Text(
            '$day',
            style: KasaTypography.tabular(
              (textTheme.bodySmall ?? const TextStyle()).copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? colors.brandOnPrimary : colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
