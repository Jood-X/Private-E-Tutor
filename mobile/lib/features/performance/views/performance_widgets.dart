import 'package:flutter/material.dart';

import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/performance_models.dart';

/// "Forces", "Unit: Motion", "Lesson: Friction" or "Questions without a topic".
String groupLabel(AppLocalizations l10n, PerformanceGroupKind kind, String? name) => switch ((kind, name)) {
  (PerformanceGroupKind.topic, final name?) => name,
  (PerformanceGroupKind.unit, final name?) => l10n.groupUnit(name),
  (PerformanceGroupKind.lesson, final name?) => l10n.groupLesson(name),
  _ => l10n.groupUntagged,
};

String levelLabel(AppLocalizations l10n, PerformanceLevel level) => switch (level) {
  PerformanceLevel.needsWork => l10n.levelNeedsWork,
  PerformanceLevel.developing => l10n.levelDeveloping,
  PerformanceLevel.strong => l10n.levelStrong,
  PerformanceLevel.notEnoughData => l10n.levelNotEnoughData,
};

/// Whole percent ("63%"): finer precision suggests more certainty than a handful of questions gives.
String percentLabel(AppLocalizations l10n, double percent) => l10n.performancePercent(percent.round().toString());

/// The level as a chip. Amber rather than red for "needs work": it's a nudge to practise, not a failure.
Widget levelChip(AppLocalizations l10n, PerformanceLevel level) => AppStatusChip(
  label: levelLabel(l10n, level),
  tone: switch (level) {
    PerformanceLevel.needsWork => StatusTone.warning,
    PerformanceLevel.developing => StatusTone.info,
    PerformanceLevel.strong => StatusTone.success,
    PerformanceLevel.notEnoughData => StatusTone.neutral,
  },
);

/// The bar's fill: each meets 3:1 against the track. The level is always also written out, never colour alone.
Color _barColor(PerformanceLevel level) => switch (level) {
  PerformanceLevel.needsWork => AppColors.accentText,
  PerformanceLevel.developing => AppColors.primary,
  PerformanceLevel.strong => AppColors.success,
  PerformanceLevel.notEnoughData => AppColors.inputBorder,
};

/// One group: name and percent, a bar, then the level and a detail line. Screen readers hear it as one sentence.
class PerformanceTile extends StatelessWidget {
  const PerformanceTile({
    required this.label,
    required this.percent,
    required this.level,
    required this.detail,
    this.onTap,
    super.key,
  });

  final String label;
  final double percent;
  final PerformanceLevel level;
  final String detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final percentText = percentLabel(l10n, percent);
    return AppCard(
      onTap: onTap,
      child: Semantics(
        container: true,
        label: '$label, $percentText, ${levelLabel(l10n, level)}, $detail',
        button: onTap != null,
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(label, style: textTheme.titleMedium)),
                const SizedBox(width: AppSpacing.sm),
                Text(percentText, style: textTheme.titleMedium, textDirection: TextDirection.ltr),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            ClipRRect(
              borderRadius: const BorderRadius.all(AppRadii.pill),
              child: LinearProgressIndicator(
                value: (percent / 100).clamp(0.0, 1.0),
                minHeight: 8,
                backgroundColor: AppColors.track,
                color: _barColor(level),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                levelChip(l10n, level),
                Text(detail, style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The overall result at the top of a performance screen.
class PerformanceSummaryCard extends StatelessWidget {
  const PerformanceSummaryCard({required this.percent, required this.level, required this.detail, super.key});

  final double percent;
  final PerformanceLevel level;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final percentText = percentLabel(l10n, percent);
    return AppCard(
      child: Semantics(
        container: true,
        label: '${l10n.performanceOverall}, $percentText, ${levelLabel(l10n, level)}, $detail',
        excludeSemantics: true,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.performanceOverall, style: textTheme.titleSmall),
                  Text(percentText, style: textTheme.headlineMedium, textDirection: TextDirection.ltr),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(detail, style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
                ],
              ),
            ),
            levelChip(l10n, level),
          ],
        ),
      ),
    );
  }
}

/// A student's results in a course: overall, how it's worked out, then each group weakest first.
class CoursePerformanceView extends StatelessWidget {
  const CoursePerformanceView({required this.performance, required this.emptyMessage, super.key});

  final CoursePerformance performance;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    if (performance.isEmpty) return AppEmptyState(message: emptyMessage, icon: Icons.insights_outlined);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PerformanceSummaryCard(
          percent: performance.percent ?? 0,
          level: performance.level,
          detail: l10n.performanceBasedOn(performance.questionCount),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(l10n.performanceHowItWorks, style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
        const SizedBox(height: AppSpacing.lg),
        for (final group in performance.groups) ...[
          PerformanceTile(
            label: groupLabel(l10n, group.kind, group.name),
            percent: group.percent,
            level: group.level,
            detail: l10n.performanceCorrect(group.correctCount, group.questionCount),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}

/// A tappable card that opens a performance screen from a course page.
class PerformanceEntryCard extends StatelessWidget {
  const PerformanceEntryCard({required this.title, required this.hint, required this.onTap, super.key});

  final String title;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      onTap: onTap,
      child: Semantics(
        button: true,
        child: Row(
          children: [
            const Icon(Icons.insights_rounded, color: AppColors.primary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(title, style: textTheme.titleMedium), Text(hint, style: textTheme.bodySmall)],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.inkMuted),
          ],
        ),
      ),
    );
  }
}
