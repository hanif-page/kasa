import 'package:flutter/material.dart';

import 'package:kasa_app/theme/theme.dart';

/// Option descriptor for [SegmentedSwitch].
class SegmentedOption<T> {
  const SegmentedOption({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// Crisp segmented control used across Quick Entry, Analytics, and Settings.
class SegmentedSwitch<T> extends StatelessWidget {
  const SegmentedSwitch({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<SegmentedOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);

    return Container(
      padding: const EdgeInsets.all(KasaSpacing.xs),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(KasaRadii.sm),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: _SegmentedSegment<T>(
                option: option,
                isSelected: option.value == selected,
                onTap: () => onChanged(option.value),
              ),
            ),
        ],
      ),
    );
  }
}

class _SegmentedSegment<T> extends StatelessWidget {
  const _SegmentedSegment({
    required this.option,
    required this.isSelected,
    required this.onTap,
  });

  final SegmentedOption<T> option;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final fgColor = isSelected ? colors.textPrimary : colors.textSecondary;

    return Semantics(
      selected: isSelected,
      button: true,
      label: option.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(KasaSpacing.sm),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(
              horizontal: KasaSpacing.sm,
              vertical: KasaSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: isSelected ? colors.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(KasaSpacing.sm),
              border: Border.all(
                color: isSelected ? colors.border : Colors.transparent,
                width: 1,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (option.icon != null) ...[
                  Icon(option.icon, size: 15, color: fgColor),
                  const SizedBox(width: KasaSpacing.xs),
                ],
                Flexible(
                  child: Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: KasaTypography.rowTitle.copyWith(
                      fontSize: 13,
                      fontWeight:
                          isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: fgColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
