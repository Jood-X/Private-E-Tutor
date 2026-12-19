import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../design_system/components/app_progress_bar.dart';
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../app_mode/controllers/app_mode_cubit.dart';
import '../../content/models/content_models.dart';
import '../../content/views/content_labels.dart';
import '../controllers/learning_cubits.dart';
import '../models/learning_models.dart';

/// The student's courses: approved first, then pending, then past requests.
class MyLearningScreen extends StatelessWidget {
  const MyLearningScreen({required this.createController, super.key});

  final MyLearningCubit Function() createController;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController()..load(), child: const _MyLearningView());
}

class _MyLearningView extends StatelessWidget {
  const _MyLearningView();

  static const _order = [
    EnrollmentStatus.approved,
    EnrollmentStatus.pending,
    EnrollmentStatus.rejected,
    EnrollmentStatus.revoked,
    EnrollmentStatus.withdrawn,
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<MyLearningCubit>();
    final enrollments = context.watch<MyLearningCubit>().state;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.navLearning)),
      body: RefreshIndicator(
        onRefresh: cubit.load,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.pageGutter),
          children: [
            LoadableView(
              loadable: enrollments,
              onRetry: cubit.load,
              builder: (items) {
                if (items.isEmpty) {
                  // Single-teacher mode (D43): the second tab holds the teacher's courses instead of a search.
                  final singleTeacher = context.read<AppModeCubit>().isSingleTeacher;
                  return Column(
                    children: [
                      AppEmptyState(
                        message: singleTeacher ? l10n.myLearningEmptySingleTeacher : l10n.myLearningEmpty,
                        icon: Icons.school_outlined,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      FilledButton.icon(
                        onPressed: () => context.go(AppRoutes.discover),
                        icon: Icon(singleTeacher ? Icons.menu_book_rounded : Icons.search_rounded),
                        label: Text(singleTeacher ? l10n.myLearningSeeCourses : l10n.discoverTitle),
                      ),
                    ],
                  );
                }
                final sorted = [...items]..sort((a, b) => _order.indexOf(a.status).compareTo(_order.indexOf(b.status)));
                return Column(
                  children: [
                    for (final item in sorted) ...[
                      _EnrollmentCard(
                        item: item,
                        onTap: () async {
                          await context.push(AppRoutes.studentCourse(item.courseId));
                          await cubit.load();
                        },
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _EnrollmentCard extends StatelessWidget {
  const _EnrollmentCard({required this.item, required this.onTap});

  final MyEnrollment item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final canOpen = item.status == EnrollmentStatus.approved || item.status == EnrollmentStatus.pending;

    return AppCard(
      onTap: canOpen ? onTap : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(item.courseTitle, style: textTheme.titleMedium)),
              enrollmentStatusChip(l10n, item.status),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text('${item.subjectName} · ${l10n.byTeacher(item.teacherName)}', style: textTheme.bodyMedium),
          if (item.decisionNote case final note? when note.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(l10n.decisionNoteFromTeacher(note), style: textTheme.bodyMedium?.copyWith(color: AppColors.inkMuted)),
          ],
          if (item.status == EnrollmentStatus.approved && item.totalLessons > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            AppProgressBar(
              completed: item.completedLessons,
              total: item.totalLessons,
              label: l10n.lessonsProgress(item.completedLessons, item.totalLessons),
            ),
          ],
        ],
      ),
    );
  }
}
