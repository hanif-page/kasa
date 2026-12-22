import 'package:flutter/material.dart';

import 'kasa_colors.dart';
import 'kasa_spacing.dart';
import 'kasa_typography.dart';

/// Material 3 Light and Dark themes for Kasa.
///
/// Built exclusively from [KasaColors], [KasaSpacing], [KasaRadii], and
/// [KasaTypography] with flat surfaces and 1px hairline borders.
abstract final class KasaTheme {
  static ThemeData light() => _build(Brightness.light, KasaColors.light);

  static ThemeData dark() => _build(Brightness.dark, KasaColors.dark);

  static ThemeData _build(Brightness brightness, KasaColors colors) {
    final textTheme = KasaTypography.buildTextTheme(colors);
    final hairline = BorderSide(color: colors.border, width: 1);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.brandPrimary,
      onPrimary: colors.brandOnPrimary,
      secondary: colors.brandAccent,
      onSecondary: colors.brandHeroInk,
      error: colors.expense,
      onError: colors.surface,
      surface: colors.surface,
      onSurface: colors.textPrimary,
      surfaceContainerLowest: colors.canvas,
      surfaceContainerLow: colors.surface,
      surfaceContainer: colors.surfaceSubtle,
      surfaceContainerHigh: colors.surfaceSubtle,
      surfaceContainerHighest: colors.border,
      onSurfaceVariant: colors.textSecondary,
      outline: colors.border,
      outlineVariant: colors.border,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: KasaTypography.fontFamily,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: colors.canvas,
      canvasColor: colors.canvas,
      extensions: <ThemeExtension<dynamic>>[colors],
      appBarTheme: AppBarTheme(
        backgroundColor: colors.canvas,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: KasaTypography.sectionTitle.copyWith(
          color: colors.textPrimary,
        ),
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KasaRadii.lg),
          side: hairline,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceSubtle,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: KasaSpacing.lg,
          vertical: KasaSpacing.md,
        ),
        hintStyle: KasaTypography.rowTitle.copyWith(
          fontWeight: FontWeight.w400,
          color: colors.textMuted,
        ),
        labelStyle: KasaTypography.timestamp.copyWith(
          fontWeight: FontWeight.w500,
          color: colors.textSecondary,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KasaRadii.sm),
          borderSide: hairline,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KasaRadii.sm),
          borderSide: hairline,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KasaRadii.sm),
          borderSide: BorderSide(color: colors.brandAccent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KasaRadii.sm),
          borderSide: BorderSide(color: colors.expense, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KasaRadii.sm),
          borderSide: BorderSide(color: colors.expense, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.brandPrimary,
          foregroundColor: colors.brandOnPrimary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: KasaSpacing.xl,
            vertical: KasaSpacing.md,
          ),
          textStyle: KasaTypography.rowTitle.copyWith(
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KasaRadii.sm),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.brandPrimary,
          foregroundColor: colors.brandOnPrimary,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(
            horizontal: KasaSpacing.xl,
            vertical: KasaSpacing.md,
          ),
          textStyle: KasaTypography.rowTitle.copyWith(
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KasaRadii.sm),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.textPrimary,
          side: hairline,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: KasaSpacing.lg,
            vertical: KasaSpacing.md,
          ),
          textStyle: KasaTypography.rowTitle.copyWith(
            fontWeight: FontWeight.w500,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KasaRadii.sm),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.brandPrimary,
          textStyle: KasaTypography.rowTitle.copyWith(
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KasaRadii.sm),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.brandPrimary,
        foregroundColor: colors.brandOnPrimary,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KasaRadii.md),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KasaRadii.lg),
          side: hairline,
        ),
        titleTextStyle: KasaTypography.sectionTitle.copyWith(
          color: colors.textPrimary,
        ),
        contentTextStyle: KasaTypography.rowTitle.copyWith(
          fontWeight: FontWeight.w400,
          color: colors.textSecondary,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalBarrierColor: colors.canvas.withValues(alpha: 0.72),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(KasaRadii.lg),
          ),
          side: hairline,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.brandHero,
        contentTextStyle: KasaTypography.rowTitle.copyWith(
          color: colors.brandHeroInk,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KasaRadii.sm),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surfaceSubtle,
        selectedColor: colors.bgAccent,
        disabledColor: colors.surfaceSubtle,
        side: hairline,
        labelStyle: KasaTypography.timestamp.copyWith(
          fontWeight: FontWeight.w500,
          color: colors.textPrimary,
        ),
        secondaryLabelStyle: KasaTypography.timestamp.copyWith(
          fontWeight: FontWeight.w600,
          color: colors.income,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KasaRadii.pill),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: KasaSpacing.md,
          vertical: KasaSpacing.xs,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.surface;
          }
          return colors.textMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.brandAccent;
          }
          return colors.surfaceSubtle;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.brandAccent;
          }
          return colors.border;
        }),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colors.bgAccent,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return IconThemeData(color: colors.income, size: 22);
          }
          return IconThemeData(color: colors.textSecondary, size: 22);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return KasaTypography.statusLabel.copyWith(color: colors.income);
          }
          return KasaTypography.statusLabel.copyWith(
            fontWeight: FontWeight.w500,
            color: colors.textSecondary,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: colors.surface,
        elevation: 0,
        indicatorColor: colors.bgAccent,
        selectedIconTheme: IconThemeData(color: colors.income, size: 22),
        unselectedIconTheme:
            IconThemeData(color: colors.textSecondary, size: 22),
        selectedLabelTextStyle: KasaTypography.statusLabel.copyWith(
          color: colors.income,
        ),
        unselectedLabelTextStyle: KasaTypography.statusLabel.copyWith(
          fontWeight: FontWeight.w500,
          color: colors.textSecondary,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KasaRadii.sm),
          side: hairline,
        ),
        textStyle: KasaTypography.rowTitle.copyWith(color: colors.textPrimary),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.brandHero,
          borderRadius: BorderRadius.circular(KasaSpacing.sm),
        ),
        textStyle: KasaTypography.timestamp.copyWith(
          color: colors.brandHeroInk,
        ),
      ),
    );
  }
}
