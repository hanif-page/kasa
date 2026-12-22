/// Supported timeframe filter presets across dashboard, ledger, and analytics.
enum TimeframePreset {
  activeCycle,
  allTime,
  last30Days,
  customRange,
}

/// A UTC half-open date/time range `[start, end)`.
class DateRange {
  const DateRange({
    required this.start,
    required this.end,
  });

  /// Inclusive start instant.
  final DateTime start;

  /// Exclusive end instant.
  final DateTime end;

  /// Returns a copy with both bounds normalized to UTC.
  DateRange toUtc() => DateRange(start: start.toUtc(), end: end.toUtc());

  /// Returns `true` when [instant] falls inside `[start, end)`.
  bool contains(DateTime instant) {
    final utc = instant.toUtc();
    return !utc.isBefore(start.toUtc()) && utc.isBefore(end.toUtc());
  }

  /// Elapsed duration between [start] and [end].
  Duration get duration => end.toUtc().difference(start.toUtc());

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is DateRange &&
            start.toUtc().isAtSameMomentAs(other.start.toUtc()) &&
            end.toUtc().isAtSameMomentAs(other.end.toUtc()));
  }

  @override
  int get hashCode => Object.hash(
      start.toUtc().microsecondsSinceEpoch, end.toUtc().microsecondsSinceEpoch);

  @override
  String toString() =>
      'DateRange(start: ${start.toUtc().toIso8601String()}, end: ${end.toUtc().toIso8601String()})';
}

/// Clamps a user's custom cycle start day into the safe range `1..28`.
int clampCycleStartDay(int cycleStartDay) => cycleStartDay.clamp(1, 28);

/// Returns the number of calendar days in the given UTC `(year, month)`.
///
/// Correctly accounts for leap years (e.g., Feb 2024 = 29, Feb 2025 = 28).
int daysInMonthUtc(int year, int month) {
  return DateTime.utc(year, month + 1, 0).day;
}

/// Computes the half-open UTC active billing/budget cycle `[start, end)`
/// containing [referenceUtc] for the given [cycleStartDay].
///
/// [cycleStartDay] is safely clamped to `1..28` so shorter months (including
/// February in leap and non-leap years) never overflow or throw.
DateRange computeActiveCycle(DateTime referenceUtc, int cycleStartDay) {
  final ref = referenceUtc.toUtc();
  final clampedDay = clampCycleStartDay(cycleStartDay);

  final currentMonthDay = _clampedDayForMonth(ref.year, ref.month, clampedDay);

  if (ref.day >= currentMonthDay) {
    final start = DateTime.utc(ref.year, ref.month, currentMonthDay);
    final (nextYear, nextMonth) = _shiftYearMonth(ref.year, ref.month, 1);
    final endDay = _clampedDayForMonth(nextYear, nextMonth, clampedDay);
    final end = DateTime.utc(nextYear, nextMonth, endDay);
    return DateRange(start: start, end: end);
  } else {
    final (prevYear, prevMonth) = _shiftYearMonth(ref.year, ref.month, -1);
    final startDay = _clampedDayForMonth(prevYear, prevMonth, clampedDay);
    final start = DateTime.utc(prevYear, prevMonth, startDay);
    final end = DateTime.utc(ref.year, ref.month, currentMonthDay);
    return DateRange(start: start, end: end);
  }
}

/// Returns [periodCount] consecutive cycles ending with the cycle containing
/// [referenceUtc], ordered oldest to newest.
List<DateRange> computeRecentCycles({
  required DateTime referenceUtc,
  required int cycleStartDay,
  required int periodCount,
}) {
  if (periodCount <= 0) {
    return const [];
  }

  final clampedDay = clampCycleStartDay(cycleStartDay);
  final active = computeActiveCycle(referenceUtc, clampedDay);
  final anchorYear = active.start.year;
  final anchorMonth = active.start.month;

  final cycles = <DateRange>[];
  for (var offset = -(periodCount - 1); offset <= 0; offset++) {
    final (startYear, startMonth) =
        _shiftYearMonth(anchorYear, anchorMonth, offset);
    final (endYear, endMonth) = _shiftYearMonth(startYear, startMonth, 1);
    final start = DateTime.utc(
      startYear,
      startMonth,
      _clampedDayForMonth(startYear, startMonth, clampedDay),
    );
    final end = DateTime.utc(
      endYear,
      endMonth,
      _clampedDayForMonth(endYear, endMonth, clampedDay),
    );
    cycles.add(DateRange(start: start, end: end));
  }
  return cycles;
}

/// Resolves a [TimeframePreset] into a concrete UTC half-open [DateRange].
DateRange resolveTimeframe(
  TimeframePreset preset, {
  required DateTime nowUtc,
  required int cycleStartDay,
  DateRange? customRange,
}) {
  final utc = nowUtc.toUtc();
  switch (preset) {
    case TimeframePreset.activeCycle:
      return computeActiveCycle(utc, cycleStartDay);
    case TimeframePreset.last30Days:
      final todayStart = DateTime.utc(utc.year, utc.month, utc.day);
      return DateRange(
        start: todayStart.subtract(const Duration(days: 29)),
        end: todayStart.add(const Duration(days: 1)),
      );
    case TimeframePreset.allTime:
      return DateRange(
        start: DateTime.utc(1970, 1, 1),
        end: DateTime.utc(9999, 12, 31, 23, 59, 59),
      );
    case TimeframePreset.customRange:
      if (customRange == null) {
        throw ArgumentError.notNull('customRange');
      }
      final normalized = customRange.toUtc();
      if (normalized.end.isBefore(normalized.start)) {
        throw ArgumentError.value(
          customRange,
          'customRange',
          'customRange.end must not be before customRange.start',
        );
      }
      return normalized;
  }
}

int _clampedDayForMonth(int year, int month, int desiredDay) {
  final maxDay = daysInMonthUtc(year, month);
  return desiredDay > maxDay ? maxDay : desiredDay;
}

(int, int) _shiftYearMonth(int year, int month, int deltaMonths) {
  final totalMonths = (year * 12 + (month - 1)) + deltaMonths;
  final nextYear = totalMonths ~/ 12;
  final nextMonth = (totalMonths % 12) + 1;
  return (nextYear, nextMonth);
}
