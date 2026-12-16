import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/state/loadable.dart';
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../controllers/performance_cubits.dart';
import '../models/performance_models.dart';
import 'performance_widgets.dart';

/// A pull-to-refresh page around one [LoadableCubit] value.
class _LoadablePage<C extends Cubit<Loadable<T>>, T> extends StatelessWidget {
  const _LoadablePage({required this.title, required this.onRefresh, required this.builder});

  final String Function(T? value) title;
  final Future<void> Function() onRefresh;
  final Widget Function(T value) builder;

  @override
  Widget build(BuildContext context) {
    final loadable = context.watch<C>().state;
    return Scaffold(
      appBar: AppBar(title: Text(title(loadable.value), maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.pageGutter),
          children: [LoadableView(loadable: loadable, onRetry: onRefresh, builder: builder)],
        ),
      ),
    );
  }
}

/// The student's own results by topic in one course.
class MyPerformanceScreen extends StatelessWidget {
  const MyPerformanceScreen({required this.createController, super.key});

  final MyPerformanceCubit Function() createController;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return BlocProvider(
      create: (_) => createController()..load(),
      child: Builder(
        builder:
            (context) => _LoadablePage<MyPerformanceCubit, CoursePerformance>(
              title: (_) => l10n.performanceTitle,
              onRefresh: context.read<MyPerformanceCubit>().load,
              builder: (value) => CoursePerformanceView(performance: value, emptyMessage: l10n.performanceEmpty),
            ),
      ),
    );
  }
}

/// One student's results by topic, for their teacher.
class StudentPerformanceScreen extends StatelessWidget {
  const StudentPerformanceScreen({required this.createController, super.key});

  final StudentPerformanceCubit Function() createController;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return BlocProvider(
      create: (_) => createController()..load(),
      child: Builder(
        builder:
            (context) => _LoadablePage<StudentPerformanceCubit, StudentCoursePerformance>(
              title: (value) => value?.studentName ?? l10n.performanceTitle,
              onRefresh: context.read<StudentPerformanceCubit>().load,
              builder:
                  (value) => CoursePerformanceView(performance: value.performance, emptyMessage: l10n.studentNoResults),
            ),
      ),
    );
  }
}

/// The class view: each topic across the class (weakest first), then each student with their weakest topic.
class ClassPerformanceScreen extends StatelessWidget {
  const ClassPerformanceScreen({required this.createController, required this.onOpenStudent, super.key});

  final ClassPerformanceCubit Function() createController;
  final void Function(BuildContext context, StudentPerformanceSummary student) onOpenStudent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return BlocProvider(
      create: (_) => createController()..load(),
      child: Builder(
        builder:
            (context) => _LoadablePage<ClassPerformanceCubit, ClassPerformance>(
              title: (_) => l10n.classPerformanceTitle,
              onRefresh: context.read<ClassPerformanceCubit>().load,
              builder: (value) => _ClassView(performance: value, onOpenStudent: onOpenStudent),
            ),
      ),
    );
  }
}

class _ClassView extends StatelessWidget {
  const _ClassView({required this.performance, required this.onOpenStudent});

  final ClassPerformance performance;
  final void Function(BuildContext context, StudentPerformanceSummary student) onOpenStudent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final students = l10n.classStudentsWithResults(performance.studentsWithResults, performance.studentCount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (performance.percent case final percent?) ...[
          PerformanceSummaryCard(percent: percent, level: performance.level, detail: students),
          const SizedBox(height: AppSpacing.sm),
          Text(l10n.performanceHowItWorks, style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
        ] else
          AppEmptyState(message: l10n.classPerformanceEmpty, icon: Icons.insights_outlined),
        if (performance.groups.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          Semantics(header: true, child: Text(l10n.classTopicsHeader, style: textTheme.titleLarge)),
          const SizedBox(height: AppSpacing.sm),
          for (final group in performance.groups) ...[
            PerformanceTile(
              label: groupLabel(l10n, group.kind, group.name),
              percent: group.percent,
              level: group.level,
              detail: [
                l10n.classGroupStudents(group.studentCount),
                if (group.studentsNeedingWork > 0) l10n.classNeedWork(group.studentsNeedingWork),
              ].join(' · '),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
        if (performance.students.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          Semantics(header: true, child: Text(l10n.classStudentsHeader, style: textTheme.titleLarge)),
          const SizedBox(height: AppSpacing.sm),
          for (final student in performance.students) ...[
            _StudentRow(student: student, onTap: () => onOpenStudent(context, student)),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ],
    );
  }
}

class _StudentRow extends StatelessWidget {
  const _StudentRow({required this.student, required this.onTap});

  final StudentPerformanceSummary student;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final weakest = student.weakest;
    final detail =
        !student.hasResults
            ? l10n.studentNoResults
            : weakest != null
            ? l10n.studentWeakest(groupLabel(l10n, weakest.kind, weakest.name))
            : l10n.levelNotEnoughData;
    final percent = student.percent;
    final percentText = percent == null ? null : percentLabel(l10n, percent);

    return AppCard(
      onTap: onTap,
      child: Semantics(
        container: true,
        button: true,
        label: [
          student.name,
          if (percentText != null) percentText,
          if (student.hasResults) levelLabel(l10n, student.level),
          detail,
        ].join(', '),
        excludeSemantics: true,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(student.name, style: textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(detail, style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            if (percentText != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(percentText, style: textTheme.titleMedium, textDirection: TextDirection.ltr),
                  const SizedBox(height: AppSpacing.xxs),
                  levelChip(l10n, student.level),
                ],
              ),
            const Icon(Icons.chevron_right_rounded, color: AppColors.inkMuted),
          ],
        ),
      ),
    );
  }
}
