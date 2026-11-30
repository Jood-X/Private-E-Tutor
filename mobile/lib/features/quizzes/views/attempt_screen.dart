import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../controllers/attempt_cubit.dart';
import '../models/quiz_models.dart';
import 'answer_option_tile.dart';

/// Takes a quiz: one question per page, answers saved as they are chosen, a countdown when there is a time limit, and
/// the result (with review when allowed) once submitted.
class AttemptScreen extends StatelessWidget {
  const AttemptScreen({required this.createController, super.key});

  final AttemptCubit Function() createController;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController()..start(), child: const _AttemptView());
}

class _AttemptView extends StatelessWidget {
  const _AttemptView();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<AttemptCubit>();
    final loadable = context.select((AttemptCubit cubit) => cubit.state.attempt);
    final attempt = loadable.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(attempt?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (attempt != null && !attempt.isSubmitted && attempt.deadline != null)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
              child: _Countdown(deadline: attempt.deadline!, onTimeUp: cubit.refresh),
            ),
        ],
      ),
      body:
          attempt == null
              ? Padding(
                padding: const EdgeInsets.all(AppSpacing.pageGutter),
                child: LoadableView(loadable: loadable, onRetry: cubit.start, builder: (_) => const SizedBox.shrink()),
              )
              : attempt.isSubmitted
              ? _ResultView(attempt: attempt)
              : _QuestionView(attempt: attempt),
    );
  }
}

/// Remaining time, read out only at 5 and 1 minutes (not every second).
class _Countdown extends StatefulWidget {
  const _Countdown({required this.deadline, required this.onTimeUp});

  final DateTime deadline;
  final Future<void> Function() onTimeUp;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _timer;
  Duration _left = Duration.zero;
  final Set<int> _announced = {};

  Duration _remaining() {
    final left = widget.deadline.difference(DateTime.now().toUtc());
    return left.isNegative ? Duration.zero : left;
  }

  @override
  void initState() {
    super.initState();
    _left = _remaining();
    // Minutes already passed when the screen opens aren't announced again.
    _announced.addAll([
      for (final minutes in const [5, 1])
        if (_left.inSeconds <= minutes * 60) minutes,
    ]);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _tick() {
    final left = _remaining();
    setState(() => _left = left);
    for (final minutes in const [5, 1]) {
      if (left.inSeconds <= minutes * 60 && left.inSeconds > 0 && _announced.add(minutes)) {
        final message = AppLocalizations.of(context).timeAlmostUp(minutes);
        unawaited(SemanticsService.announce(message, Directionality.of(context)));
      }
    }

    if (left <= Duration.zero) {
      _timer?.cancel();
      // The server submits the attempt once the deadline (+ grace) has passed; reload to show the result.
      Future<void>.delayed(const Duration(seconds: 35), widget.onTimeUp);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final minutes = _left.inMinutes;
    final seconds = (_left.inSeconds % 60).toString().padLeft(2, '0');
    final text = '$minutes:$seconds';
    final urgent = _left.inSeconds <= 60;
    return Semantics(
      label: l10n.timeLeft(text),
      excludeSemantics: true,
      child: Chip(
        avatar: Icon(Icons.timer_outlined, size: 18, color: urgent ? AppColors.error : AppColors.inkMuted),
        label: Text(text, textDirection: TextDirection.ltr),
        labelStyle: TextStyle(
          color: urgent ? AppColors.error : null,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _QuestionView extends StatelessWidget {
  const _QuestionView({required this.attempt});

  final Attempt attempt;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<AttemptCubit>();
    final state = context.watch<AttemptCubit>().state;
    final index = state.current.clamp(0, attempt.questions.length - 1);
    final question = attempt.questions[index];
    final total = attempt.questions.length;
    final last = index == total - 1;
    final multiple = question.type == QuestionType.multipleChoice;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.pageGutter),
            children: [
              Semantics(
                label: l10n.questionOf(index + 1, total),
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(l10n.questionOf(index + 1, total), style: textTheme.labelLarge),
                    const SizedBox(height: AppSpacing.xs),
                    ClipRRect(
                      borderRadius: const BorderRadius.all(AppRadii.pill),
                      child: LinearProgressIndicator(
                        value: (index + 1) / total,
                        minHeight: 6,
                        backgroundColor: AppColors.primarySoft,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              Semantics(header: true, child: Text(question.stem, style: textTheme.titleLarge)),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '${multiple ? l10n.chooseAll : l10n.chooseOne} · ${l10n.quizPoints(formatPoints(question.points))}',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              for (final option in question.options) ...[
                AnswerOptionTile(
                  text: option.text,
                  multiple: multiple,
                  selected: question.selected.contains(option.id),
                  onTap: () async {
                    final failure = await cubit.choose(question.questionId, option.id);
                    if (failure != null && context.mounted) showFailure(context, failure);
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              Semantics(
                liveRegion: true,
                child: Text(
                  state.saving.contains(question.questionId)
                      ? l10n.savingAnswer
                      : (question.isAnswered ? l10n.answerSaved : ''),
                  style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted),
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pageGutter,
              AppSpacing.xs,
              AppSpacing.pageGutter,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                if (index > 0)
                  Expanded(
                    child: OutlinedButton(onPressed: () => cubit.goTo(index - 1), child: Text(l10n.actionPrevious)),
                  ),
                if (index > 0) const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child:
                      last
                          ? FilledButton(
                            onPressed: state.submitting ? null : () => _submit(context, attempt),
                            child: Text(l10n.actionSubmit),
                          )
                          : FilledButton(onPressed: () => cubit.goTo(index + 1), child: Text(l10n.actionNext)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _submit(BuildContext context, Attempt attempt) async {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<AttemptCubit>();
    final unanswered = attempt.questions.length - attempt.answeredCount;
    if (!await confirm(context, message: l10n.confirmSubmitQuiz(unanswered), confirmLabel: l10n.actionSubmit)) return;
    final failure = await cubit.submit();
    if (failure != null && context.mounted) showFailure(context, failure);
  }
}

class _ResultView extends StatelessWidget {
  const _ResultView({required this.attempt});

  final Attempt attempt;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final score = attempt.score ?? 0;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.pageGutter),
      children: [
        if (attempt.status == AttemptStatus.autoSubmitted) ...[
          Text(l10n.timeUp, style: textTheme.bodyLarge),
          const SizedBox(height: AppSpacing.sm),
        ],
        AppCard(
          child: Semantics(
            liveRegion: true,
            child: Column(
              children: [
                Text(l10n.quizResultTitle, style: textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '${formatPoints(score)} / ${formatPoints(attempt.maxScore)}',
                  style: textTheme.displaySmall,
                  textDirection: TextDirection.ltr,
                ),
                if (attempt.percent case final percent?)
                  Text('${percent.round()}%', style: textTheme.titleMedium, textDirection: TextDirection.ltr),
                if (attempt.passed case final passed?) ...[
                  const SizedBox(height: AppSpacing.xs),
                  AppStatusChip(
                    label: passed ? l10n.quizPassed : l10n.quizNotPassed,
                    tone: passed ? StatusTone.success : StatusTone.warning,
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (!attempt.reviewAvailable)
          Text(l10n.reviewHidden, style: textTheme.bodyMedium)
        else
          for (final (index, question) in attempt.questions.indexed) ...[
            _ReviewedQuestion(number: index + 1, question: question),
            const SizedBox(height: AppSpacing.md),
          ],
        const SizedBox(height: AppSpacing.md),
        OutlinedButton(onPressed: () => Navigator.of(context).maybePop(), child: Text(l10n.backToCourse)),
      ],
    );
  }
}

class _ReviewedQuestion extends StatelessWidget {
  const _ReviewedQuestion({required this.number, required this.question});

  final int number;
  final AttemptQuestion question;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final correct = question.isCorrect ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('$number. ${question.stem}', style: textTheme.titleMedium)),
            AppStatusChip(
              label: !question.isAnswered ? l10n.noAnswerGiven : (correct ? l10n.answerCorrect : l10n.answerIncorrect),
              tone: correct ? StatusTone.success : StatusTone.danger,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final option in question.options) ...[
          AnswerOptionTile(
            text: option.text,
            multiple: question.type == QuestionType.multipleChoice,
            selected: question.selected.contains(option.id),
            review: switch (option.isCorrect) {
              true => OptionReview.correct,
              false when question.selected.contains(option.id) => OptionReview.wrongChoice,
              _ => OptionReview.none,
            },
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        if (question.explanation case final explanation? when explanation.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: const BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.all(AppRadii.card),
            ),
            child: Text(explanation, style: textTheme.bodyMedium),
          ),
      ],
    );
  }
}
