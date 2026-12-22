import 'package:flutter/material.dart';

import 'kasa_colors.dart';

/// Typography scale for Kasa (`Inter`) with mandatory tabular numerals helper.
abstract final class KasaTypography {
  static const String fontFamily = 'Inter';

  static const List<FontFeature> tabularFeatures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static const TextStyle displayAmount = TextStyle(
    fontFamily: fontFamily,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    height: 1.15,
    letterSpacing: -0.6,
    fontFeatures: tabularFeatures,
  );

  static const TextStyle sectionTitle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    height: 1.25,
    letterSpacing: -0.3,
  );

  static const TextStyle pocketBalance = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w600,
    height: 1.3,
    letterSpacing: -0.1,
    fontFeatures: tabularFeatures,
  );

  static const TextStyle rowTitle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );

  static const TextStyle timestamp = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    height: 1.35,
    fontFeatures: tabularFeatures,
  );

  static const TextStyle statusLabel = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    height: 1.2,
    letterSpacing: 0.2,
  );

  /// Returns a copy of [style] with `FontFeature.tabularFigures()` enabled.
  static TextStyle tabular(TextStyle style) {
    final existing = style.fontFeatures ?? const <FontFeature>[];
    final hasTabular = existing.any((f) => f.feature == 'tnum' && f.value == 1);
    if (hasTabular) return style;
    return style.copyWith(
      fontFeatures: <FontFeature>[
        ...existing,
        const FontFeature.tabularFigures(),
      ],
    );
  }

  static TextTheme buildTextTheme(KasaColors colors) {
    return TextTheme(
      displayLarge: displayAmount.copyWith(color: colors.textPrimary),
      displayMedium: displayAmount.copyWith(
        fontSize: 28,
        color: colors.textPrimary,
      ),
      headlineMedium: sectionTitle.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        color: colors.textPrimary,
      ),
      headlineSmall: sectionTitle.copyWith(color: colors.textPrimary),
      titleLarge: sectionTitle.copyWith(color: colors.textPrimary),
      titleMedium: pocketBalance.copyWith(color: colors.textPrimary),
      titleSmall: rowTitle.copyWith(
        fontWeight: FontWeight.w600,
        color: colors.textPrimary,
      ),
      bodyLarge: rowTitle.copyWith(color: colors.textPrimary),
      bodyMedium: rowTitle.copyWith(
        fontWeight: FontWeight.w400,
        color: colors.textPrimary,
      ),
      bodySmall: timestamp.copyWith(color: colors.textSecondary),
      labelLarge: rowTitle.copyWith(
        fontWeight: FontWeight.w600,
        color: colors.textPrimary,
      ),
      labelMedium: timestamp.copyWith(
        fontWeight: FontWeight.w500,
        color: colors.textSecondary,
      ),
      labelSmall: statusLabel.copyWith(color: colors.textSecondary),
    );
  }
}
