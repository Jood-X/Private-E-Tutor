import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../design_system/components/app_progress_bar.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../assignments/controllers/assignment_cubits.dart';
import '../../assignments/views/course_assignments_section.dart';
import '../../content/models/content_models.dart';
import '../../content/views/content_labels.dart';
import '../../performance/views/performance_widgets.dart';
import '../../quizzes/controllers/attempt_cubit.dart';
import '../../quizzes/views/course_quizzes_section.dart';
import '../controllers/learning_cubits.dart';
import '../models/learning_models.dart';

/// A course for the student: the outline once approved, otherwise a status banner.
class StudentCourseScreen extends StatelessWidget {
  const StudentCourseScreen({
    required this.createController,
    this.createQuizzesController,
    this.createAssignmentsController,
    super.key,
  });

  final StudentCourseCubit Function() createController;

  /// The course's quizzes (shown once the student is approved).
  final CourseQuizzesCubit Function()? createQuizzesController;

  /// The course's assignments (shown once the student is approved).
  final CourseAssignmentsCubit Function()? createAssignmentsController;

  @override
  Widget build(BuildContext context) {
    final quizzes = createQuizzesController;
    final assignments = createAssignmentsController;
    Widget view = BlocProvider(
      create: (_) => createController()..load(),
      child: _StudentCourseView(showQuizzes: quizzes != null, showAssignments: assignments != null),
    );
    if (quizzes != null) view = BlocProvider(create: (_) => quizzes()..load(), child: view);
    if (assignments != null) view = BlocProvider(create: (_) => assignments()..load(), child: view);
    return view;
  }
}

class _StudentCourseView extends StatelessWidget {
  const _StudentCourseView({required this.showQuizzes, required this.showAssignments});

  final bool showQuizzes;
  final bool showAssignments;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<StudentCourseCubit>();
    final course = context.watch<StudentCourseCubit>().state;

    return Scaffold(
      appBar: AppBar(title: Text(course.value?.title ?? '')),
      body: RefreshIndicator(
        onRefresh: cubit.load,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.pageGutter),
          children: [
            LoadableView(
              loadable: course,
              onRetry: cubit.load,
              builder: (value) => _Course(course: value, showQuizzes: showQuizzes, showAssignments: showAssignments),
            ),
          ],
        ),
      ),
    );
  }
}

class _Course extends StatelessWidget {
  const _Course({required this.course, required this.showQuizzes, required this.showAssignments});

  final StudentCourse course;
  final bool showQuizzes;
  final bool showAssignments;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final status = course.enrollmentStatus;
    final units = course.units;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${course.subjectName} · ${course.gradeLevelName}\n${l10n.byTeacher(course.teacherName)}',
                style: textTheme.bodyMedium,
              ),
            ),
            if (status != null) enrollmentStatusChip(l10n, status),
          ],
        ),
        if (course.description.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(course.description, style: textTheme.bodyLarge),
        ],
        const SizedBox(height: AppSpacing.lg),
        if (units != null) ...[
          if (course.totalLessons > 0) ...[
            AppProgressBar(
              completed: course.completedLessons,
              total: course.totalLessons,
              label: l10n.lessonsProgress(course.completedLessons, course.totalLessons),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (showQuizzes) ...[
            PerformanceEntryCard(
              title: l10n.performanceTitle,
              hint: l10n.performanceEntryHint,
              onTap: () => context.push(AppRoutes.myPerformance(course.id)),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          for (final unit in units) ...[_UnitSection(unit: unit), const SizedBox(height: AppSpacing.md)],
          if (showAssignments) ...[const SizedBox(height: AppSpacing.sm), const CourseAssignmentsSection()],
          if (showQuizzes) ...[const SizedBox(height: AppSpacing.sm), const CourseQuizzesSection()],
        ] else ...[
          _InfoBanner(text: status == EnrollmentStatus.pending ? l10n.coursePendingInfo : l10n.courseLockedInfo),
          if (status != EnrollmentStatus.pending) ...[
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              onPressed: () => context.push(AppRoutes.teacherProfile(course.teacherId)),
              child: Text(l10n.requestToJoin),
            ),
          ],
        ],
        // Private lessons don't need an enrollment first (decision D14).
        const SizedBox(height: AppSpacing.md),
        _PrivateLessonsCard(course: course),
        if (status == EnrollmentStatus.pending || status == EnrollmentStatus.approved) ...[
          const SizedBox(height: AppSpacing.lg),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.error),
              onPressed: () async {
                final cubit = context.read<StudentCourseCubit>();
                if (!await confirm(context, message: l10n.confirmWithdraw, confirmLabel: l10n.actionWithdraw)) return;
                final failure = await cubit.withdraw();
                if (failure != null && context.mounted) showFailure(context, failure);
              },
              child: Text(l10n.actionWithdraw),
            ),
          ),
        ],
      ],
    );
  }
}

class _UnitSection extends StatelessWidget {
  const _UnitSection({required this.unit});

  final StudentUnit unit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text(unit.title, style: textTheme.titleMedium)),
          for (final lesson in unit.lessons)
            InkWell(
              onTap: () => context.push(AppRoutes.studentLesson(lesson.id)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppSizes.minTouchTarget),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Row(
                    children: [
                      _LessonStatusIcon(status: lesson.status),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(child: Text(lesson.title, style: textTheme.bodyLarge)),
                      if (lesson.estimatedMinutes case final minutes?)
                        Text(
                          l10n.lessonMinutes(minutes),
                          style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted),
                        ),
                      const Icon(Icons.chevron_right_rounded, color: AppColors.inkMuted),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PrivateLessonsCard extends StatelessWidget {
  const _PrivateLessonsCard({required this.course});

  final StudentCourse course;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const ExcludeSemantics(child: Icon(Icons.event_available_outlined, color: AppColors.primary)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Semantics(header: true, child: Text(l10n.bookLessonsEntryTitle, style: textTheme.titleMedium)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(l10n.bookLessonsEntryBody(course.teacherName), style: textTheme.bodyMedium),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.tonal(
              onPressed: () => context.push(AppRoutes.bookLessons(course.id)),
              child: Text(l10n.bookLessonsEntryAction),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoBanner extends StatelessWidget {
  const _InfoBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Row(
      children: [
        const Icon(Icons.lock_clock_outlined, color: AppColors.inkMuted),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyLarge)),
      ],
    ),
  );
}

/// Done, started or not started, with a spoken label (the icon alone carries no meaning for screen readers).
class _LessonStatusIcon extends StatelessWidget {
  const _LessonStatusIcon({required this.status});

  final LessonProgressStatus? status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (icon, color, label) = switch (status) {
      LessonProgressStatus.completed => (Icons.check_circle_rounded, AppColors.success, l10n.progressCompleted),
      LessonProgressStatus.inProgress => (Icons.timelapse_rounded, AppColors.primary, l10n.progressInProgress),
      null => (Icons.play_lesson_outlined, AppColors.inkMuted, null),
    };
    return Semantics(label: label, child: Icon(icon, size: 20, color: color));
  }
}
