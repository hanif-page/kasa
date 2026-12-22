import 'package:flutter/material.dart';

/// Verified Light & Dark color tokens from Kasa Figma Design System.
///
/// Never hardcode ad-hoc hex colors outside this class; consume via
/// `KasaColors.of(context)`.
@immutable
class KasaColors extends ThemeExtension<KasaColors> {
  const KasaColors({
    required this.canvas,
    required this.surface,
    required this.surfaceSubtle,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.brandPrimary,
    required this.brandOnPrimary,
    required this.brandAccent,
    required this.brandHero,
    required this.brandHeroInk,
    required this.brandHeroMuted,
    required this.bgAccent,
    required this.income,
    required this.expense,
    required this.transfer,
    required this.warning,
    required this.textWarning,
    required this.bgWarning,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceSubtle;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color brandPrimary;
  final Color brandOnPrimary;
  final Color brandAccent;
  final Color brandHero;
  final Color brandHeroInk;
  final Color brandHeroMuted;
  final Color bgAccent;
  final Color income;
  final Color expense;
  final Color transfer;
  final Color warning;
  final Color textWarning;
  final Color bgWarning;

  /// Subtle tinted backgrounds derived strictly from semantic palette tokens.
  Color get bgIncome => bgAccent;
  Color get bgExpense => expense.withValues(alpha: 0.12);
  Color get bgTransfer => transfer.withValues(alpha: 0.12);

  static const KasaColors light = KasaColors(
    canvas: Color(0xFFF8F9FA),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFF1F3F5),
    border: Color(0xFFE6E8EC),
    textPrimary: Color(0xFF0F1419),
    textSecondary: Color(0xFF5B6472),
    textMuted: Color(0xFF8C96A5),
    brandPrimary: Color(0xFF0F172A),
    brandOnPrimary: Color(0xFFFFFFFF),
    brandAccent: Color(0xFF10B981),
    brandHero: Color(0xFF102B25),
    brandHeroInk: Color(0xFFF4FFF9),
    brandHeroMuted: Color(0xFFAAD1C1),
    bgAccent: Color(0xFFE7F7F0),
    income: Color(0xFF059669),
    expense: Color(0xFFDC2626),
    transfer: Color(0xFF2563EB),
    warning: Color(0xFFD97706),
    textWarning: Color(0xFF914900),
    bgWarning: Color(0xFFFFF5E6),
  );

  static const KasaColors dark = KasaColors(
    canvas: Color(0xFF0B0D10),
    surface: Color(0xFF13161B),
    surfaceSubtle: Color(0xFF1C2028),
    border: Color(0xFF242933),
    textPrimary: Color(0xFFF3F5F7),
    textSecondary: Color(0xFF94A0B2),
    textMuted: Color(0xFF636E7E),
    brandPrimary: Color(0xFFF8FAFC),
    brandOnPrimary: Color(0xFF0F172A),
    brandAccent: Color(0xFF10B981),
    brandHero: Color(0xFF142720),
    brandHeroInk: Color(0xFFF4FFF9),
    brandHeroMuted: Color(0xFFAAD1C1),
    bgAccent: Color(0xFF153127),
    income: Color(0xFF34D399),
    expense: Color(0xFFF87171),
    transfer: Color(0xFF60A5FA),
    warning: Color(0xFFFBBF24),
    textWarning: Color(0xFFFBBF24),
    bgWarning: Color(0xFF322716),
  );

  static KasaColors of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<KasaColors>() ??
        (theme.brightness == Brightness.dark ? dark : light);
  }

  @override
  KasaColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceSubtle,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? brandPrimary,
    Color? brandOnPrimary,
    Color? brandAccent,
    Color? brandHero,
    Color? brandHeroInk,
    Color? brandHeroMuted,
    Color? bgAccent,
    Color? income,
    Color? expense,
    Color? transfer,
    Color? warning,
    Color? textWarning,
    Color? bgWarning,
  }) {
    return KasaColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      brandPrimary: brandPrimary ?? this.brandPrimary,
      brandOnPrimary: brandOnPrimary ?? this.brandOnPrimary,
      brandAccent: brandAccent ?? this.brandAccent,
      brandHero: brandHero ?? this.brandHero,
      brandHeroInk: brandHeroInk ?? this.brandHeroInk,
      brandHeroMuted: brandHeroMuted ?? this.brandHeroMuted,
      bgAccent: bgAccent ?? this.bgAccent,
      income: income ?? this.income,
      expense: expense ?? this.expense,
      transfer: transfer ?? this.transfer,
      warning: warning ?? this.warning,
      textWarning: textWarning ?? this.textWarning,
      bgWarning: bgWarning ?? this.bgWarning,
    );
  }

  @override
  KasaColors lerp(covariant ThemeExtension<KasaColors>? other, double t) {
    if (other is! KasaColors) return this;
    return KasaColors(
      canvas: Color.lerp(canvas, other.canvas, t) ?? canvas,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      surfaceSubtle:
          Color.lerp(surfaceSubtle, other.surfaceSubtle, t) ?? surfaceSubtle,
      border: Color.lerp(border, other.border, t) ?? border,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t) ?? textPrimary,
      textSecondary:
          Color.lerp(textSecondary, other.textSecondary, t) ?? textSecondary,
      textMuted: Color.lerp(textMuted, other.textMuted, t) ?? textMuted,
      brandPrimary:
          Color.lerp(brandPrimary, other.brandPrimary, t) ?? brandPrimary,
      brandOnPrimary:
          Color.lerp(brandOnPrimary, other.brandOnPrimary, t) ?? brandOnPrimary,
      brandAccent: Color.lerp(brandAccent, other.brandAccent, t) ?? brandAccent,
      brandHero: Color.lerp(brandHero, other.brandHero, t) ?? brandHero,
      brandHeroInk:
          Color.lerp(brandHeroInk, other.brandHeroInk, t) ?? brandHeroInk,
      brandHeroMuted:
          Color.lerp(brandHeroMuted, other.brandHeroMuted, t) ?? brandHeroMuted,
      bgAccent: Color.lerp(bgAccent, other.bgAccent, t) ?? bgAccent,
      income: Color.lerp(income, other.income, t) ?? income,
      expense: Color.lerp(expense, other.expense, t) ?? expense,
      transfer: Color.lerp(transfer, other.transfer, t) ?? transfer,
      warning: Color.lerp(warning, other.warning, t) ?? warning,
      textWarning: Color.lerp(textWarning, other.textWarning, t) ?? textWarning,
      bgWarning: Color.lerp(bgWarning, other.bgWarning, t) ?? bgWarning,
    );
  }
}
