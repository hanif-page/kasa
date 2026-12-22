import 'package:flutter/material.dart';

import 'package:kasa_app/theme/theme.dart';

/// Displays a monetary value with mandatory tabular numerals and masks it
/// cleanly as [maskText] when Privacy Mode is enabled.
class PrivacyMaskedText extends StatelessWidget {
  const PrivacyMaskedText(
    this.text, {
    super.key,
    required this.isPrivate,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.maskText = '••••••••',
  });

  final String text;
  final bool isPrivate;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final String maskText;

  @override
  Widget build(BuildContext context) {
    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final tabularStyle = KasaTypography.tabular(baseStyle);

    return Semantics(
      label: isPrivate ? 'Hidden amount' : text,
      excludeSemantics: true,
      child: Text(
        isPrivate ? maskText : text,
        style: tabularStyle,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
      ),
    );
  }
}
