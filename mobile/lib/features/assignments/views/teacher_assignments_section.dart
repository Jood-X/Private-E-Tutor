import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/api/api_result.dart';
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../../quizzes/models/quiz_models.dart' show formatPoints;
import '../controllers/assignment_cubits.dart';
import '../models/assignment_models.dart';
import 'assignment_settings_screen.dart';
import 'assignment_widgets.dart';

/// The assignments of a course, in the course editor. Needs a [CourseAssignmentListCubit] above it.
class TeacherAssignmentsSection extends StatelessWidget {
  const TeacherAssignmentsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<CourseAssignmentListCubit>();
    final assignments = context.watch<CourseAssignmentListCubit>().state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(l10n.assignmentsTitle, style: Theme.of(context).textTheme.titleLarge),
              ),
            ),
            TextButton.icon(
              onPressed: () => _create(context),
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.newAssignment),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        LoadableView(
          loadable: assignments,
          onRetry: cubit.load,
          builder:
              (items) =>
                  items.isEmpty
                      ? AppEmptyState(message: l10n.assignmentsEmpty, icon: Icons.assignment_outlined)
                      : Column(
                        children: [
                          for (final assignment in items) ...[
                            _AssignmentRow(assignment: assignment),
                            const SizedBox(height: AppSpacing.sm),
                          ],
                        ],
                      ),
        ),
      ],
    );
  }

  Future<void> _create(BuildContext context) async {
    final cubit = context.read<CourseAssignmentListCubit>();
    final settings = await Navigator.of(
      context,
    ).push<AssignmentSettings>(MaterialPageRoute(builder: (_) => const AssignmentSettingsScreen()));
    if (settings == null || !context.mounted) return;
    switch (await cubit.create(settings)) {
      case ApiSuccess(:final value):
        if (!context.mounted) return;
        await context.push(AppRoutes.assignmentEditor(value.id));
        await cubit.load();
      case ApiError(:final failure):
        if (context.mounted) showFailure(context, failure);
    }
  }
}

class _AssignmentRow extends StatelessWidget {
  const _AssignmentRow({required this.assignment});

  final TeacherAssignmentSummary assignment;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      onTap: () async {
        final cubit = context.read<CourseAssignmentListCubit>();
        await context.push(AppRoutes.assignmentEditor(assignment.id));
        await cubit.load();
      },
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(assignment.title, style: textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  [
                    if (assignment.dueAt case final due?)
                      l10n.assignmentDue(formatDateTime(context, due))
                    else
                      l10n.assignmentNoDueDate,
                    l10n.quizPoints(formatPoints(assignment.maxPoints)),
                    l10n.handedInCount(assignment.submittedCount),
                  ].join(' · '),
                  style: textTheme.bodyMedium,
                ),
                if (assignment.toGrade > 0) ...[
                  const SizedBox(height: AppSpacing.xs),
                  AppStatusChip(label: l10n.toGradeCount(assignment.toGrade), tone: StatusTone.warning),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          contentStatusChip(l10n, assignment.status),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}
