import 'package:flutter/material.dart';

import 'package:kasa_app/theme/theme.dart';

/// One-tap global Privacy Mode eye toggle.
class PrivacyToggleButton extends StatelessWidget {
  const PrivacyToggleButton({
    super.key,
    required this.isPrivate,
    required this.onPressed,
    this.compact = false,
  });

  final bool isPrivate;
  final VoidCallback onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final icon =
        isPrivate ? Icons.visibility_off_outlined : Icons.visibility_outlined;
    final tooltip = isPrivate ? 'Show balances' : 'Hide balances';
    final bgColor = isPrivate ? colors.bgAccent : colors.surface;
    final fgColor = isPrivate ? colors.income : colors.textSecondary;
    final borderColor =
        isPrivate ? colors.brandAccent.withValues(alpha: 0.45) : colors.border;

    if (compact) {
      return Tooltip(
        message: tooltip,
        child: Material(
          color: bgColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KasaRadii.sm),
            side: BorderSide(color: borderColor, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              width: 36,
              height: 36,
              child: Icon(icon, size: 18, color: fgColor),
            ),
          ),
        ),
      );
    }

    return Tooltip(
      message: tooltip,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KasaRadii.pill),
          side: BorderSide(color: borderColor, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: KasaSpacing.md,
              vertical: KasaSpacing.sm,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: fgColor),
                const SizedBox(width: KasaSpacing.xs + 2),
                Text(
                  isPrivate ? 'Private' : 'Visible',
                  style: KasaTypography.statusLabel.copyWith(color: fgColor),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
