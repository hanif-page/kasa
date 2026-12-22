/// Integer minor-unit currency formatting and parsing.
///
/// Strictly avoids `double` and floating-point arithmetic:
/// - `IDR` stores whole Rupiah (`0` decimal places, e.g. `15000` -> `Rp15.000`).
/// - `USD` (and `usd_value_cents`) stores integer cents (`2` decimal places,
///   e.g. `1250` -> `\$12.50`).
abstract final class MoneyFormat {
  static final RegExp _idrGroupedPattern = RegExp(r'^\d{1,3}(?:\.\d{3})+$');
  static final RegExp _usdGroupedPattern = RegExp(r'^\d{1,3}(?:,\d{3})+$');
  static final RegExp _digitsOnlyPattern = RegExp(r'^\d+$');

  /// Returns the decimal exponent (minor-unit precision) for [currencyCode].
  static int decimalPlacesFor(String currencyCode) {
    switch (currencyCode.trim().toUpperCase()) {
      case 'IDR':
        return 0;
      case 'USD':
        return 2;
      default:
        return 0;
    }
  }

  /// Formats an integer minor-unit amount without any floating-point conversion.
  ///
  /// When [signed] is `true`, positive non-zero amounts are prefixed with `+`.
  static String format(
    int amountMinor, {
    String currencyCode = 'IDR',
    bool signed = false,
  }) {
    final code = currencyCode.trim().toUpperCase();
    final isNegative = amountMinor < 0;
    final unsignedDigits = amountMinor.toString().replaceFirst('-', '');

    final String signPrefix;
    if (isNegative) {
      signPrefix = '-';
    } else if (signed && amountMinor > 0) {
      signPrefix = '+';
    } else {
      signPrefix = '';
    }

    switch (code) {
      case 'USD':
        final padded = unsignedDigits.padLeft(3, '0');
        final wholePart = padded.substring(0, padded.length - 2);
        final centsPart = padded.substring(padded.length - 2);
        final groupedWhole = _insertThousandsSeparator(wholePart, ',');
        return '$signPrefix\$$groupedWhole.$centsPart';
      case 'IDR':
        final groupedWhole = _insertThousandsSeparator(unsignedDigits, '.');
        return '${signPrefix}Rp$groupedWhole';
      default:
        final groupedWhole = _insertThousandsSeparator(unsignedDigits, ',');
        return '$signPrefix$code $groupedWhole';
    }
  }

  /// Parses a user-entered monetary string into exact integer minor units.
  ///
  /// Strips currency prefixes (`Rp`, `\$`), whitespace (including NBSP), and
  /// valid thousand separators (`.` for `IDR`, `,` for `USD`).
  /// Returns `null` for empty, malformed, fractional-IDR, or overflowing input.
  /// Never uses `double.parse`.
  static int? parseToMinor(String raw, {String currencyCode = 'IDR'}) {
    final code = currencyCode.trim().toUpperCase();
    var cleaned = raw.replaceAll(RegExp(r'[\s\u00A0]+'), '');
    if (cleaned.isEmpty) {
      return null;
    }

    var signCount = 0;
    var isNegative = false;

    if (cleaned.startsWith('-') || cleaned.startsWith('+')) {
      isNegative = cleaned.startsWith('-');
      signCount++;
      cleaned = cleaned.substring(1);
    }

    if (code == 'IDR') {
      final upper = cleaned.toUpperCase();
      if (upper.startsWith('RP')) {
        cleaned = cleaned.substring(2);
      } else if (upper.startsWith('IDR')) {
        cleaned = cleaned.substring(3);
      }
    } else if (code == 'USD') {
      final upper = cleaned.toUpperCase();
      if (cleaned.startsWith(r'$')) {
        cleaned = cleaned.substring(1);
      } else if (upper.startsWith('USD')) {
        cleaned = cleaned.substring(3);
      }
    } else {
      final upper = cleaned.toUpperCase();
      if (upper.startsWith(code)) {
        cleaned = cleaned.substring(code.length);
      }
    }

    if (cleaned.startsWith('-') || cleaned.startsWith('+')) {
      if (signCount > 0) {
        return null;
      }
      isNegative = cleaned.startsWith('-');
      cleaned = cleaned.substring(1);
    }

    if (cleaned.isEmpty) {
      return null;
    }

    if (code == 'USD') {
      return _parseUsdCents(cleaned, isNegative: isNegative);
    }

    // IDR and default integer-minor currencies: '.' is thousand separator only.
    if (cleaned.contains(',')) {
      return null;
    }

    final String digits;
    if (cleaned.contains('.')) {
      if (!_idrGroupedPattern.hasMatch(cleaned)) {
        return null;
      }
      digits = cleaned.replaceAll('.', '');
    } else {
      if (!_digitsOnlyPattern.hasMatch(cleaned)) {
        return null;
      }
      digits = cleaned;
    }

    return _toSignedInt(digits, isNegative: isNegative);
  }

  static int? _parseUsdCents(String cleaned, {required bool isNegative}) {
    final dotParts = cleaned.split('.');
    if (dotParts.length > 2) {
      return null;
    }

    final rawWhole = dotParts[0];
    final rawFrac = dotParts.length == 2 ? dotParts[1] : '';

    if (rawWhole.isEmpty && rawFrac.isEmpty) {
      return null;
    }

    String wholeDigits;
    if (rawWhole.isEmpty) {
      wholeDigits = '0';
    } else if (rawWhole.contains(',')) {
      if (!_usdGroupedPattern.hasMatch(rawWhole)) {
        return null;
      }
      wholeDigits = rawWhole.replaceAll(',', '');
    } else {
      if (!_digitsOnlyPattern.hasMatch(rawWhole)) {
        return null;
      }
      wholeDigits = rawWhole;
    }

    if (rawFrac.isNotEmpty) {
      if (!_digitsOnlyPattern.hasMatch(rawFrac) || rawFrac.length > 2) {
        return null;
      }
    }

    if (dotParts.length == 2 && rawFrac.isEmpty) {
      return null;
    }

    final centsDigits = rawFrac.padRight(2, '0');
    return _toSignedInt('$wholeDigits$centsDigits', isNegative: isNegative);
  }

  static int? _toSignedInt(String unsignedDigits, {required bool isNegative}) {
    final normalized = unsignedDigits.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final candidate =
        isNegative && normalized != '0' ? '-$normalized' : normalized;
    return int.tryParse(candidate);
  }

  static String _insertThousandsSeparator(String digits, String separator) {
    if (digits.length <= 3) {
      return digits;
    }
    final buffer = StringBuffer();
    final leading = digits.length % 3;
    if (leading > 0) {
      buffer.write(digits.substring(0, leading));
      buffer.write(separator);
    }
    for (var i = leading; i < digits.length; i += 3) {
      if (i > leading) {
        buffer.write(separator);
      }
      buffer.write(digits.substring(i, i + 3));
    }
    return buffer.toString();
  }
}
