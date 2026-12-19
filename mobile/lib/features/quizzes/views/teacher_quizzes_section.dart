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
import '../../teaching/controllers/teacher_courses_cubit.dart';
import '../../teaching/models/teaching_models.dart';
import '../controllers/teacher_quiz_cubits.dart';
import '../models/quiz_models.dart';
import 'quiz_settings_screen.dart';

/// The quizzes and mock exams of a course, in the course editor. Needs a [CourseQuizListCubit] above it.
class TeacherQuizzesSection extends StatelessWidget {
  const TeacherQuizzesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<CourseQuizListCubit>();
    final quizzes = context.watch<CourseQuizListCubit>().state;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(l10n.quizzesTitle, style: Theme.of(context).textTheme.titleLarge),
              ),
            ),
            TextButton.icon(
              onPressed: () => _create(context),
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.newQuiz),
            ),
          ],
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () {
              final courseId = context.read<CourseEditorCubit>().state.value?.id;
              if (courseId != null) context.push(AppRoutes.courseTopics(courseId));
            },
            icon: const Icon(Icons.sell_outlined),
            label: Text(l10n.topicsManage),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        LoadableView(
          loadable: quizzes,
          onRetry: cubit.load,
          builder:
              (items) =>
                  items.isEmpty
                      ? AppEmptyState(message: l10n.quizzesEmpty, icon: Icons.quiz_outlined)
                      : Column(
                        children: [
                          for (final quiz in items) ...[_QuizRow(quiz: quiz), const SizedBox(height: AppSpacing.sm)],
                        ],
                      ),
        ),
      ],
    );
  }

  Future<void> _create(BuildContext context) async {
    final cubit = context.read<CourseQuizListCubit>();
    final course = context.read<CourseEditorCubit>().state.value;
    final lessons = course == null ? const <LessonOption>[] : lessonOptions(course);
    final settings = await Navigator.of(
      context,
    ).push<QuizSettings>(MaterialPageRoute(builder: (_) => QuizSettingsScreen(lessons: lessons)));
    if (settings == null || !context.mounted) return;
    switch (await cubit.create(settings)) {
      case ApiSuccess(:final value):
        if (!context.mounted) return;
        await context.push(AppRoutes.quizEditor(value.id));
        await cubit.load();
      case ApiError(:final failure):
        if (context.mounted) showFailure(context, failure);
    }
  }
}

class _QuizRow extends StatelessWidget {
  const _QuizRow({required this.quiz});

  final QuizSummary quiz;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      onTap: () async {
        final cubit = context.read<CourseQuizListCubit>();
        await context.push(AppRoutes.quizEditor(quiz.id));
        await cubit.load();
      },
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(quiz.title, style: textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  [
                    quiz.kind == AssessmentKind.exam ? l10n.kindExam : l10n.kindQuiz,
                    l10n.quizQuestionCount(quiz.questionCount),
                    l10n.quizAttemptCount(quiz.attemptCount),
                  ].join(' · '),
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          contentStatusChip(l10n, quiz.status),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}
