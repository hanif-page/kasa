import 'package:flutter/material.dart';
import 'package:kasa_app/theme/theme.dart';
import 'package:kasa_app/widgets/widgets.dart';

/// Concise step-by-step quick-start guide shown when a user has zero pockets
/// or zero custom categories (Kasa starts every user with zero default categories).
class OnboardingGuideCard extends StatelessWidget {
  const OnboardingGuideCard({
    super.key,
    required this.hasPockets,
    required this.hasCategories,
    required this.hasTransactions,
    required this.onAddPocket,
    required this.onManageCategories,
    required this.onLogTransaction,
  });

  final bool hasPockets;
  final bool hasCategories;
  final bool hasTransactions;
  final VoidCallback onAddPocket;
  final VoidCallback onManageCategories;
  final VoidCallback onLogTransaction;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);
    final completedCount = (hasPockets ? 1 : 0) +
        (hasCategories ? 1 : 0) +
        (hasTransactions ? 1 : 0);

    return KasaCard(
      padding: const EdgeInsets.all(20),
      color: colors.surface,
      borderColor: colors.brandAccent.withValues(alpha: 0.35),
      radius: KasaRadii.lg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.bgAccent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.rocket_launch_rounded,
                  size: 18,
                  color: colors.brandAccent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Quick Start',
                      style: KasaTypography.pocketBalance.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Personalize Kasa in 3 quick steps',
                      style: KasaTypography.timestamp.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.bgAccent,
                  borderRadius: BorderRadius.circular(KasaRadii.pill),
                ),
                child: Text(
                  '$completedCount/3 done',
                  style: KasaTypography.tabular(
                    KasaTypography.statusLabel.copyWith(
                      color: colors.income,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _ProgressBar(completedCount: completedCount, total: 3),
          const SizedBox(height: 16),
          _OnboardingStepRow(
            stepNumber: 1,
            completed: hasPockets,
            title: 'Create a pocket group & pocket',
            description:
                'Organize accounts like Cash, Bank, or Manual Investments.',
            actionLabel: hasPockets ? 'Add More' : 'Add Pocket',
            onAction: onAddPocket,
          ),
          Divider(height: 20, thickness: 1, color: colors.border),
          _OnboardingStepRow(
            stepNumber: 2,
            completed: hasCategories,
            title: 'Add your own categories',
            description:
                'Kasa starts with zero default categories so everything fits you.',
            actionLabel: hasCategories ? 'Manage' : 'Add Categories',
            onAction: onManageCategories,
          ),
          Divider(height: 20, thickness: 1, color: colors.border),
          _OnboardingStepRow(
            stepNumber: 3,
            completed: hasTransactions,
            title: 'Log your first transaction',
            description:
                'Record an income, expense, or transfer in 4 minimal fields.',
            actionLabel: hasTransactions ? 'Log Another' : 'Log First',
            onAction: onLogTransaction,
            enabled: hasPockets,
          ),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.completedCount,
    required this.total,
  });

  final int completedCount;
  final int total;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(KasaRadii.pill),
      child: SizedBox(
        height: 6,
        child: Row(
          children: [
            if (completedCount > 0)
              Expanded(
                flex: completedCount,
                child: ColoredBox(color: colors.brandAccent),
              ),
            if (completedCount < total)
              Expanded(
                flex: total - completedCount,
                child: ColoredBox(color: colors.surfaceSubtle),
              ),
          ],
        ),
      ),
    );
  }
}

class _OnboardingStepRow extends StatelessWidget {
  const _OnboardingStepRow({
    required this.stepNumber,
    required this.completed,
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.onAction,
    this.enabled = true,
  });

  final int stepNumber;
  final bool completed;
  final String title;
  final String description;
  final String actionLabel;
  final VoidCallback onAction;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = KasaColors.of(context);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: completed ? colors.bgAccent : colors.surfaceSubtle,
            shape: BoxShape.circle,
            border: Border.all(
              color: completed ? colors.brandAccent : colors.border,
              width: 1,
            ),
          ),
          child: Center(
            child: completed
                ? Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: colors.income,
                  )
                : Text(
                    '$stepNumber',
                    style: KasaTypography.tabular(
                      KasaTypography.statusLabel.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: KasaTypography.rowTitle.copyWith(
                  color: completed ? colors.textSecondary : colors.textPrimary,
                  decoration: completed
                      ? TextDecoration.lineThrough
                      : TextDecoration.none,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: KasaTypography.timestamp.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        completed
            ? OutlinedButton(
                onPressed: enabled ? onAction : null,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                child: Text(actionLabel),
              )
            : FilledButton(
                onPressed: enabled ? onAction : null,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                child: Text(actionLabel),
              ),
      ],
    );
  }
}
