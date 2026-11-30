import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../controllers/attempt_cubit.dart';
import '../models/quiz_models.dart';

/// The course's quizzes and mock exams (approved students only). Needs a [CourseQuizzesCubit] above it.
class CourseQuizzesSection extends StatelessWidget {
  const CourseQuizzesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final quizzes = context.watch<CourseQuizzesCubit>().state.value;
    if (quizzes == null || quizzes.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text(l10n.quizzesTitle, style: Theme.of(context).textTheme.titleLarge)),
        const SizedBox(height: AppSpacing.xs),
        for (final quiz in quizzes) ...[_QuizCard(quiz: quiz), const SizedBox(height: AppSpacing.sm)],
      ],
    );
  }
}

class _QuizCard extends StatelessWidget {
  const _QuizCard({required this.quiz});

  final StudentQuiz quiz;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final details = [
      l10n.quizQuestionCount(quiz.questionCount),
      if (quiz.timeLimitMinutes case final minutes?) l10n.lessonMinutes(minutes),
      if (quiz.attemptsLeft case final left?) l10n.quizAttemptsLeft(left),
    ].join(' · ');
    final (label, enabled) = switch (quiz) {
      StudentQuiz(inProgressAttemptId: _?) => (l10n.actionResumeQuiz, true),
      StudentQuiz(canStart: true, attemptsUsed: > 0) => (l10n.actionRetakeQuiz, true),
      StudentQuiz(canStart: true) => (l10n.actionStartQuiz, true),
      StudentQuiz(attemptsLeft: 0) => (l10n.quizNoAttemptsLeft, false),
      _ => (l10n.quizClosed, false),
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.quiz_outlined, color: AppColors.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(quiz.title, style: textTheme.titleMedium)),
              AppStatusChip(label: quiz.kind == AssessmentKind.exam ? l10n.kindExam : l10n.kindQuiz),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(details, style: textTheme.bodyMedium),
          if (quiz.countedScore case final score?) ...[
            const SizedBox(height: AppSpacing.xs),
            AppStatusChip(
              label: l10n.quizScore(formatPoints(score), formatPoints(quiz.maxPoints)),
              tone: StatusTone.success,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            width: double.infinity,
            child:
                enabled
                    ? FilledButton(
                      onPressed: () async {
                        final cubit = context.read<CourseQuizzesCubit>();
                        await context.push(AppRoutes.studentQuiz(quiz.id));
                        await cubit.load();
                      },
                      child: Text(label),
                    )
                    : OutlinedButton(onPressed: null, child: Text(label)),
          ),
        ],
      ),
    );
  }
}
