import 'package:flutter/material.dart';

import 'package:kasa_app/theme/theme.dart';

/// Geometric brand mark for Kasa rendered via [CustomPainter].
class KasaBrandMark extends StatelessWidget {
  const KasaBrandMark({
    super.key,
    this.size = 28,
    this.onDark = false,
  });

  final double size;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final background = onDark ? colors.brandHeroInk : colors.brandHero;
    final primaryStroke = onDark ? colors.brandHero : colors.brandHeroInk;
    final accent = colors.brandAccent;

    return Semantics(
      label: 'Kasa',
      image: true,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _KasaBrandMarkPainter(
            background: background,
            primaryStroke: primaryStroke,
            accent: accent,
          ),
        ),
      ),
    );
  }
}

class _KasaBrandMarkPainter extends CustomPainter {
  const _KasaBrandMarkPainter({
    required this.background,
    required this.primaryStroke,
    required this.accent,
  });

  final Color background;
  final Color primaryStroke;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final offset = Offset((size.width - s) / 2, (size.height - s) / 2);
    final rect = offset & Size.square(s);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(s * 0.28));

    final bgPaint = Paint()..color = background;
    canvas.drawRRect(rrect, bgPaint);

    // Subtle pocket-ledger outer stem forming the vertical bar of "K".
    final stemPaint = Paint()
      ..color = primaryStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.115
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final stemX = offset.dx + s * 0.34;
    canvas.drawLine(
      Offset(stemX, offset.dy + s * 0.26),
      Offset(stemX, offset.dy + s * 0.74),
      stemPaint,
    );

    // Upper chevron arm in emerald accent to evoke crisp growth/balance.
    final upperPaint = Paint()
      ..color = accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.115
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final midPoint = Offset(offset.dx + s * 0.38, offset.dy + s * 0.50);
    canvas.drawLine(
      midPoint,
      Offset(offset.dx + s * 0.68, offset.dy + s * 0.28),
      upperPaint,
    );

    // Lower arm in primary ink completing the geometric "K".
    canvas.drawLine(
      midPoint,
      Offset(offset.dx + s * 0.68, offset.dy + s * 0.72),
      stemPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _KasaBrandMarkPainter oldDelegate) {
    return oldDelegate.background != background ||
        oldDelegate.primaryStroke != primaryStroke ||
        oldDelegate.accent != accent;
  }
}
