import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../quizzes/models/quiz_models.dart' show formatPoints;
import '../controllers/assignment_cubits.dart';
import '../models/assignment_models.dart';
import 'assignment_widgets.dart';

/// The course's assignments for an approved student. Needs a [CourseAssignmentsCubit] above it.
class CourseAssignmentsSection extends StatelessWidget {
  const CourseAssignmentsSection({super.key});

  @override
  Widget build(BuildContext context) {
    final assignments = context.watch<CourseAssignmentsCubit>().state.value;
    if (assignments == null || assignments.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(l10n.assignmentsTitle, style: Theme.of(context).textTheme.titleLarge)),
        const SizedBox(height: AppSpacing.xs),
        for (final assignment in assignments) ...[
          _AssignmentCard(assignment: assignment),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}

class _AssignmentCard extends StatelessWidget {
  const _AssignmentCard({required this.assignment});

  final StudentAssignmentSummary assignment;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final details = [
      if (assignment.dueAt case final due?)
        l10n.assignmentDue(formatDateTime(context, due))
      else
        l10n.assignmentNoDueDate,
      l10n.quizPoints(formatPoints(assignment.maxPoints)),
    ].join(' · ');
    final closed = !assignment.acceptsWork && assignment.status != SubmissionStatus.graded;

    return AppCard(
      onTap: () async {
        final cubit = context.read<CourseAssignmentsCubit>();
        await context.push(AppRoutes.studentAssignment(assignment.id));
        await cubit.load();
      },
      child: Row(
        children: [
          const Icon(Icons.assignment_outlined, color: AppColors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(assignment.title, style: textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xxs),
                Text(details, style: textTheme.bodyMedium),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    submissionChip(
                      l10n,
                      assignment.status,
                      isLate: assignment.isLate,
                      grade: switch (assignment.grade) {
                        final grade? => gradeLabel(l10n, grade, assignment.maxPoints),
                        _ => null,
                      },
                    ),
                    if (closed) AppStatusChip(label: l10n.assignmentClosed),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}
