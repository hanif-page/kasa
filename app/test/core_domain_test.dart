import 'package:flutter_test/flutter_test.dart';
import 'package:kasa_app/core/cycle.dart';
import 'package:kasa_app/core/ids.dart';
import 'package:kasa_app/core/money.dart';

void main() {
  group('KasaIds', () {
    test('generates valid unique UUIDv7 identifiers', () {
      final uuidV7Pattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      final seen = <String>{};
      for (var i = 0; i < 100; i++) {
        final id = KasaIds.newId();
        expect(uuidV7Pattern.hasMatch(id), isTrue,
            reason: 'Invalid UUIDv7: $id');
        expect(seen.add(id), isTrue, reason: 'Duplicate UUIDv7: $id');
      }
    });
  });

  group('MoneyFormat.format', () {
    test('formats IDR whole Rupiah without decimals', () {
      expect(MoneyFormat.format(0), 'Rp0');
      expect(MoneyFormat.format(500), 'Rp500');
      expect(MoneyFormat.format(15000), 'Rp15.000');
      expect(MoneyFormat.format(-15000), '-Rp15.000');
      expect(MoneyFormat.format(1234567890), 'Rp1.234.567.890');
      expect(MoneyFormat.format(15000, signed: true), '+Rp15.000');
      expect(MoneyFormat.format(-15000, signed: true), '-Rp15.000');
      expect(MoneyFormat.format(0, signed: true), 'Rp0');
    });

    test('formats USD integer cents with 2 decimals', () {
      expect(MoneyFormat.format(0, currencyCode: 'USD'), r'$0.00');
      expect(MoneyFormat.format(5, currencyCode: 'USD'), r'$0.05');
      expect(MoneyFormat.format(-5, currencyCode: 'USD'), r'-$0.05');
      expect(MoneyFormat.format(1250, currencyCode: 'USD'), r'$12.50');
      expect(
        MoneyFormat.format(123456789, currencyCode: 'USD'),
        r'$1,234,567.89',
      );
      expect(
        MoneyFormat.format(1250, currencyCode: 'usd', signed: true),
        r'+$12.50',
      );
      expect(
        MoneyFormat.format(-1250, currencyCode: 'USD', signed: true),
        r'-$12.50',
      );
      expect(
          MoneyFormat.format(0, currencyCode: 'USD', signed: true), r'$0.00');
    });

    test('preserves exact precision beyond IEEE-754 double safe integer limit',
        () {
      const large = 9007199254740993; // 2^53 + 1
      expect(MoneyFormat.format(large), 'Rp9.007.199.254.740.993');
    });
  });

  group('MoneyFormat.parseToMinor', () {
    test('parses valid IDR inputs into whole Rupiah ints', () {
      expect(MoneyFormat.parseToMinor('15000'), 15000);
      expect(MoneyFormat.parseToMinor('15.000'), 15000);
      expect(MoneyFormat.parseToMinor('Rp 15.000'), 15000);
      expect(MoneyFormat.parseToMinor('Rp\u00A01.250.000'), 1250000);
      expect(MoneyFormat.parseToMinor('-Rp15.000'), -15000);
      expect(MoneyFormat.parseToMinor('Rp -15.000'), -15000);
      expect(MoneyFormat.parseToMinor('+Rp 25.000'), 25000);
      expect(MoneyFormat.parseToMinor('0'), 0);
      expect(MoneyFormat.parseToMinor('-Rp 0'), 0);
    });

    test('rejects invalid IDR inputs', () {
      expect(MoneyFormat.parseToMinor(''), isNull);
      expect(MoneyFormat.parseToMinor('   '), isNull);
      expect(MoneyFormat.parseToMinor('Rp'), isNull);
      expect(MoneyFormat.parseToMinor('15.5'), isNull);
      expect(MoneyFormat.parseToMinor('15,000'), isNull);
      expect(MoneyFormat.parseToMinor('1.2.3'), isNull);
      expect(MoneyFormat.parseToMinor('--1000'), isNull);
      expect(MoneyFormat.parseToMinor('+-1000'), isNull);
      expect(MoneyFormat.parseToMinor('abc'), isNull);
    });

    test('parses valid USD inputs into integer cents', () {
      expect(MoneyFormat.parseToMinor('12.50', currencyCode: 'USD'), 1250);
      expect(MoneyFormat.parseToMinor(r'$12.50', currencyCode: 'USD'), 1250);
      expect(MoneyFormat.parseToMinor('12.5', currencyCode: 'USD'), 1250);
      expect(MoneyFormat.parseToMinor('12', currencyCode: 'USD'), 1200);
      expect(MoneyFormat.parseToMinor('1,234.56', currencyCode: 'USD'), 123456);
      expect(MoneyFormat.parseToMinor('.50', currencyCode: 'USD'), 50);
      expect(MoneyFormat.parseToMinor('-.50', currencyCode: 'USD'), -50);
      expect(MoneyFormat.parseToMinor(r'-$12.50', currencyCode: 'USD'), -1250);
      expect(MoneyFormat.parseToMinor(r'$-12.50', currencyCode: 'USD'), -1250);
      expect(MoneyFormat.parseToMinor('0.05', currencyCode: 'USD'), 5);
    });

    test('rejects invalid USD inputs', () {
      expect(MoneyFormat.parseToMinor('', currencyCode: 'USD'), isNull);
      expect(MoneyFormat.parseToMinor(r'$', currencyCode: 'USD'), isNull);
      expect(MoneyFormat.parseToMinor('12.505', currencyCode: 'USD'), isNull);
      expect(MoneyFormat.parseToMinor('12.', currencyCode: 'USD'), isNull);
      expect(MoneyFormat.parseToMinor('1,2.34', currencyCode: 'USD'), isNull);
      expect(MoneyFormat.parseToMinor('12.3.4', currencyCode: 'USD'), isNull);
      expect(MoneyFormat.parseToMinor('abc', currencyCode: 'USD'), isNull);
    });

    test('round-trips formatted values exactly', () {
      for (final value in [0, 1, -1, 15000, -15000, 999999999]) {
        expect(
          MoneyFormat.parseToMinor(MoneyFormat.format(value)),
          value,
        );
        expect(
          MoneyFormat.parseToMinor(
            MoneyFormat.format(value, currencyCode: 'USD'),
            currencyCode: 'USD',
          ),
          value,
        );
      }
    });
  });

  group('Cycle & Timeframe', () {
    test('daysInMonthUtc handles leap years and short months', () {
      expect(daysInMonthUtc(2024, 2), 29);
      expect(daysInMonthUtc(2025, 2), 28);
      expect(daysInMonthUtc(2000, 2), 29);
      expect(daysInMonthUtc(2100, 2), 28);
      expect(daysInMonthUtc(2025, 4), 30);
      expect(daysInMonthUtc(2025, 1), 31);
    });

    test('computeActiveCycle handles standard and cross-year cycles', () {
      final beforeStart = computeActiveCycle(DateTime.utc(2025, 1, 10), 25);
      expect(beforeStart.start, DateTime.utc(2024, 12, 25));
      expect(beforeStart.end, DateTime.utc(2025, 1, 25));

      final onStart = computeActiveCycle(DateTime.utc(2025, 1, 25), 25);
      expect(onStart.start, DateTime.utc(2025, 1, 25));
      expect(onStart.end, DateTime.utc(2025, 2, 25));

      final decEnd = computeActiveCycle(DateTime.utc(2025, 12, 31), 25);
      expect(decEnd.start, DateTime.utc(2025, 12, 25));
      expect(decEnd.end, DateTime.utc(2026, 1, 25));
    });

    test('computeActiveCycle clamps cycleStartDay to 1..28 and handles Feb',
        () {
      final leapFeb = computeActiveCycle(DateTime.utc(2024, 2, 29), 31);
      expect(leapFeb.start, DateTime.utc(2024, 2, 28));
      expect(leapFeb.end, DateTime.utc(2024, 3, 28));
      expect(leapFeb.duration.inDays, 29);

      final nonLeapFeb = computeActiveCycle(DateTime.utc(2025, 2, 15), 28);
      expect(nonLeapFeb.start, DateTime.utc(2025, 1, 28));
      expect(nonLeapFeb.end, DateTime.utc(2025, 2, 28));

      final febFirst = computeActiveCycle(DateTime.utc(2024, 2, 1), 0);
      expect(febFirst.start, DateTime.utc(2024, 2, 1));
      expect(febFirst.end, DateTime.utc(2024, 3, 1));
      expect(febFirst.duration.inDays, 29);
    });

    test('computeRecentCycles returns consecutive cycles oldest to newest', () {
      final cycles = computeRecentCycles(
        referenceUtc: DateTime.utc(2025, 3, 10),
        cycleStartDay: 15,
        periodCount: 3,
      );
      expect(cycles.length, 3);
      expect(cycles[0].start, DateTime.utc(2024, 12, 15));
      expect(cycles[0].end, DateTime.utc(2025, 1, 15));
      expect(cycles[1].start, DateTime.utc(2025, 1, 15));
      expect(cycles[1].end, DateTime.utc(2025, 2, 15));
      expect(cycles[2].start, DateTime.utc(2025, 2, 15));
      expect(cycles[2].end, DateTime.utc(2025, 3, 15));
    });

    test('resolveTimeframe resolves all presets and guards customRange', () {
      final now = DateTime.utc(2025, 5, 20, 14, 30);

      final active = resolveTimeframe(
        TimeframePreset.activeCycle,
        nowUtc: now,
        cycleStartDay: 10,
      );
      expect(active.start, DateTime.utc(2025, 5, 10));
      expect(active.end, DateTime.utc(2025, 6, 10));

      final last30 = resolveTimeframe(
        TimeframePreset.last30Days,
        nowUtc: now,
        cycleStartDay: 10,
      );
      expect(last30.duration.inDays, 30);
      expect(last30.contains(now), isTrue);

      final all = resolveTimeframe(
        TimeframePreset.allTime,
        nowUtc: now,
        cycleStartDay: 10,
      );
      expect(all.contains(now), isTrue);

      final custom = DateRange(
        start: DateTime.utc(2025, 1, 1),
        end: DateTime.utc(2025, 2, 1),
      );
      expect(
        resolveTimeframe(
          TimeframePreset.customRange,
          nowUtc: now,
          cycleStartDay: 10,
          customRange: custom,
        ),
        custom,
      );

      expect(
        () => resolveTimeframe(
          TimeframePreset.customRange,
          nowUtc: now,
          cycleStartDay: 10,
        ),
        throwsArgumentError,
      );

      expect(
        () => resolveTimeframe(
          TimeframePreset.customRange,
          nowUtc: now,
          cycleStartDay: 10,
          customRange: DateRange(
            start: DateTime.utc(2025, 2, 1),
            end: DateTime.utc(2025, 1, 1),
          ),
        ),
        throwsArgumentError,
      );
    });
  });
}
