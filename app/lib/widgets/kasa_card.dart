import 'package:flutter/material.dart';

import 'package:kasa_app/theme/theme.dart';

/// Flat crisp card primitive with 1px hairline border.
class KasaCard extends StatelessWidget {
  const KasaCard({
    super.key,
    required this.child,
    this.padding,
    this.color,
    this.borderColor,
    this.radius = KasaRadii.lg,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final resolvedRadius = BorderRadius.circular(radius);
    final resolvedColor = color ?? colors.surface;
    final resolvedBorder = borderColor ?? colors.border;
    final resolvedPadding = padding ?? const EdgeInsets.all(KasaSpacing.lg);

    return Material(
      color: resolvedColor,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: resolvedRadius,
        side: BorderSide(color: resolvedBorder, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? Padding(padding: resolvedPadding, child: child)
          : InkWell(
              onTap: onTap,
              borderRadius: resolvedRadius,
              child: Padding(padding: resolvedPadding, child: child),
            ),
    );
  }
}
