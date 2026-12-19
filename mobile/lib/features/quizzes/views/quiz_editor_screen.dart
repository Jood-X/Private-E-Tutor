import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/models/content_models.dart';
import '../../content/views/content_labels.dart';
import '../controllers/teacher_quiz_cubits.dart';
import '../models/quiz_models.dart';
import 'question_form_screen.dart';
import 'quiz_settings_screen.dart';

/// Builds one quiz: its settings, its questions (while a draft) and its status, plus the students' results.
class QuizEditorScreen extends StatelessWidget {
  const QuizEditorScreen({
    required this.createController,
    required this.createBankController,
    required this.createResultsController,
    this.loadLessons,
    super.key,
  });

  final QuizEditorCubit Function() createController;
  final BankPickerCubit Function(String courseId) createBankController;
  final QuizResultsCubit Function() createResultsController;

  /// The course's lessons, for the "part of lesson" setting.
  final Future<List<LessonOption>> Function(String courseId)? loadLessons;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => createController()..load(),
    child: _QuizEditorView(
      createBankController: createBankController,
      createResultsController: createResultsController,
    ),
  );
}

class _QuizEditorView extends StatelessWidget {
  const _QuizEditorView({required this.createBankController, required this.createResultsController});

  final BankPickerCubit Function(String courseId) createBankController;
  final QuizResultsCubit Function() createResultsController;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<QuizEditorCubit>();
    final loadable = context.watch<QuizEditorCubit>().state;
    final quiz = loadable.value;

    return Scaffold(
      appBar: AppBar(
        title: Text(quiz?.settings.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (quiz != null)
            IconButton(
              tooltip: l10n.quizResults,
              icon: const Icon(Icons.bar_chart_rounded),
              onPressed:
                  () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder:
                          (_) =>
                              QuizResultsScreen(title: quiz.settings.title, createController: createResultsController),
                    ),
                  ),
            ),
          if (quiz != null) _QuizMenu(quiz: quiz),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: cubit.load,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.pageGutter),
          children: [
            LoadableView(
              loadable: loadable,
              onRetry: cubit.load,
              builder: (value) => _QuizOutline(quiz: value, createBankController: createBankController),
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings, publish/unpublish/archive and delete.
class _QuizMenu extends StatelessWidget {
  const _QuizMenu({required this.quiz});

  final QuizDetail quiz;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<QuizEditorCubit>();
    return PopupMenuButton<VoidCallback>(
      tooltip: MaterialLocalizations.of(context).showMenuTooltip,
      onSelected: (action) => action(),
      itemBuilder:
          (_) => [
            PopupMenuItem(
              value: () async {
                final lessons = await context.findAncestorWidgetOfExactType<QuizEditorScreen>()?.loadLessons?.call(
                  quiz.courseId,
                );
                if (!context.mounted) return;
                final settings = await Navigator.of(context).push<QuizSettings>(
                  MaterialPageRoute(
                    builder: (_) => QuizSettingsScreen(initial: quiz.settings, lessons: lessons ?? const []),
                  ),
                );
                if (settings != null && context.mounted) await _run(context, cubit.saveSettings(settings));
              },
              child: Text(l10n.quizSettings),
            ),
            if (quiz.status == ContentStatus.published && !quiz.hasAttempts)
              PopupMenuItem(
                value: () => _run(context, cubit.setStatus(ContentStatus.draft)),
                child: Text(l10n.actionUnpublish),
              ),
            if (quiz.status == ContentStatus.published)
              PopupMenuItem(
                value: () => _run(context, cubit.setStatus(ContentStatus.archived)),
                child: Text(l10n.actionArchive),
              ),
            if (!quiz.hasAttempts)
              PopupMenuItem(
                value: () async {
                  if (!await confirm(
                    context,
                    message: l10n.confirmDelete(quiz.settings.title),
                    confirmLabel: l10n.actionDelete,
                  )) {
                    return;
                  }
                  final failure = await cubit.delete();
                  if (!context.mounted) return;
                  if (failure != null) {
                    showFailure(context, failure);
                  } else {
                    Navigator.of(context).pop();
                  }
                },
                child: Text(l10n.actionDelete, style: const TextStyle(color: AppColors.error)),
              ),
          ],
    );
  }
}

class _QuizOutline extends StatelessWidget {
  const _QuizOutline({required this.quiz, required this.createBankController});

  final QuizDetail quiz;
  final BankPickerCubit Function(String courseId) createBankController;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<QuizEditorCubit>();
    final settings = quiz.settings;
    final details = [
      settings.kind == AssessmentKind.exam ? l10n.kindExam : l10n.kindQuiz,
      l10n.quizPoints(formatPoints(quiz.maxPoints)),
      if (settings.timeLimitMinutes case final minutes?) l10n.lessonMinutes(minutes),
      if (settings.maxAttempts case final attempts?) l10n.quizMaxAttempts(attempts),
      if (settings.passingPercent case final percent?) l10n.quizPassMark(percent.round()),
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(details, style: textTheme.bodyMedium)),
            const SizedBox(width: AppSpacing.xs),
            contentStatusChip(l10n, quiz.status),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (quiz.status != ContentStatus.published) ...[
          AppCard(child: Text(quiz.isDraft ? l10n.quizDraftHint : l10n.quizArchivedHint, style: textTheme.bodyMedium)),
          const SizedBox(height: AppSpacing.sm),
          FilledButton(
            onPressed: quiz.questions.isEmpty ? null : () => _run(context, cubit.setStatus(ContentStatus.published)),
            child: Text(l10n.publishQuiz),
          ),
        ] else
          AppCard(
            child: Text(
              quiz.hasAttempts ? l10n.quizPublishedWithAttemptsHint : l10n.quizPublishedHint,
              style: textTheme.bodyMedium,
            ),
          ),
        const SizedBox(height: AppSpacing.xl),
        Semantics(
          header: true,
          child: Text(l10n.quizQuestionCount(quiz.questions.length), style: textTheme.titleLarge),
        ),
        const SizedBox(height: AppSpacing.xs),
        if (quiz.questions.isEmpty) AppEmptyState(message: l10n.quizNoQuestions, icon: Icons.help_outline_rounded),
        for (final (index, item) in quiz.questions.indexed) ...[
          _QuestionCard(number: index + 1, item: item, editable: quiz.isDraft, count: quiz.questions.length),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (quiz.isDraft) ...[
          const SizedBox(height: AppSpacing.xs),
          OutlinedButton.icon(
            onPressed: () async {
              final draft = await Navigator.of(context).push<QuestionDraft>(
                MaterialPageRoute(
                  builder: (_) => QuestionFormScreen(loadTopics: cubit.topics, createTopic: cubit.createTopic),
                ),
              );
              if (draft != null && context.mounted) await _run(context, cubit.addNewQuestion(draft));
            },
            icon: const Icon(Icons.add_rounded),
            label: Text(l10n.newQuestion),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: () async {
              final picked = await Navigator.of(context).push<List<BankQuestion>>(
                MaterialPageRoute(
                  builder:
                      (_) => BankPickerScreen(
                        createController: () => createBankController(quiz.courseId),
                        exclude: {for (final item in quiz.questions) item.question.id},
                      ),
                ),
              );
              if (picked != null && context.mounted) await _run(context, cubit.addFromBank(picked));
            },
            icon: const Icon(Icons.library_add_outlined),
            label: Text(l10n.addFromBank),
          ),
        ],
      ],
    );
  }
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.number, required this.item, required this.editable, required this.count});

  final int number;
  final QuizQuestion item;
  final bool editable;

  /// Questions in the quiz (for move down).
  final int count;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<QuizEditorCubit>();
    final question = item.question;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.xs, AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$number. ${question.stem}', style: textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  '${questionTypeLabel(l10n, question.type)} · ${l10n.quizPoints(formatPoints(item.points))}',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                for (final option in question.options)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          option.isCorrect ? Icons.check_circle_rounded : Icons.circle_outlined,
                          size: 18,
                          color: option.isCorrect ? AppColors.success : AppColors.inkMuted,
                          semanticLabel: option.isCorrect ? l10n.correctAnswer : null,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(child: Text(option.text, style: textTheme.bodyMedium)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (editable)
            PopupMenuButton<VoidCallback>(
              tooltip: MaterialLocalizations.of(context).showMenuTooltip,
              onSelected: (action) => action(),
              itemBuilder:
                  (_) => [
                    PopupMenuItem(
                      value: () async {
                        final draft = await Navigator.of(context).push<QuestionDraft>(
                          MaterialPageRoute(
                            builder:
                                (_) => QuestionFormScreen(
                                  initial: question,
                                  loadTopics: cubit.topics,
                                  createTopic: cubit.createTopic,
                                ),
                          ),
                        );
                        if (draft != null && context.mounted) {
                          await _run(context, cubit.editQuestion(question.id, draft));
                        }
                      },
                      child: Text(l10n.actionEdit),
                    ),
                    PopupMenuItem(
                      value: () async {
                        final text = await askForText(
                          context,
                          title: l10n.quizPointsTitle,
                          label: l10n.fieldPoints,
                          confirmLabel: l10n.actionSave,
                          initial: formatPoints(item.points),
                        );
                        final points = double.tryParse((text ?? '').replaceAll(',', '.'));
                        if (points == null || points <= 0 || !context.mounted) return;
                        await _run(context, cubit.setPoints(question.id, points));
                      },
                      child: Text(l10n.quizChangePoints),
                    ),
                    if (number > 1)
                      PopupMenuItem(
                        value: () => _run(context, cubit.shiftQuestion(question.id, -1)),
                        child: Text(l10n.actionMoveUp),
                      ),
                    if (number < count)
                      PopupMenuItem(
                        value: () => _run(context, cubit.shiftQuestion(question.id, 1)),
                        child: Text(l10n.actionMoveDown),
                      ),
                    PopupMenuItem(
                      value: () => _run(context, cubit.removeQuestion(question.id)),
                      child: Text(l10n.removeFromQuiz, style: const TextStyle(color: AppColors.error)),
                    ),
                  ],
            ),
        ],
      ),
    );
  }
}

String questionTypeLabel(AppLocalizations l10n, QuestionType type) => switch (type) {
  QuestionType.singleChoice => l10n.typeSingleChoice,
  QuestionType.multipleChoice => l10n.typeMultipleChoice,
  QuestionType.trueFalse => l10n.typeTrueFalse,
};

/// Picks questions from the course's bank. Returns the chosen ones, in the order they were picked.
class BankPickerScreen extends StatelessWidget {
  const BankPickerScreen({required this.createController, required this.exclude, super.key});

  final BankPickerCubit Function() createController;

  /// Questions already in the quiz.
  final Set<String> exclude;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController()..load(), child: _BankPickerView(exclude: exclude));
}

class _BankPickerView extends StatefulWidget {
  const _BankPickerView({required this.exclude});

  final Set<String> exclude;

  @override
  State<_BankPickerView> createState() => _BankPickerViewState();
}

class _BankPickerViewState extends State<_BankPickerView> {
  final _search = TextEditingController();
  final List<BankQuestion> _picked = [];
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => context.read<BankPickerCubit>().load(text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<BankPickerCubit>();
    final loadable = context.watch<BankPickerCubit>().state;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.questionBank)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.pageGutter, AppSpacing.sm, AppSpacing.pageGutter, 0),
            child: TextField(
              controller: _search,
              onChanged: _onSearch,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                labelText: l10n.searchQuestions,
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.pageGutter),
              children: [
                LoadableView(
                  loadable: loadable,
                  onRetry: cubit.load,
                  builder: (items) {
                    final available = items.where((item) => !widget.exclude.contains(item.id)).toList();
                    if (available.isEmpty) {
                      return AppEmptyState(message: l10n.questionBankEmpty, icon: Icons.inventory_2_outlined);
                    }
                    return Column(
                      children: [
                        for (final question in available)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _picked.any((item) => item.id == question.id),
                            onChanged:
                                (checked) => setState(() {
                                  _picked.removeWhere((item) => item.id == question.id);
                                  if (checked ?? false) _picked.add(question);
                                }),
                            title: Text(question.stem, maxLines: 3, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              '${questionTypeLabel(l10n, question.type)} · '
                              '${l10n.quizPoints(formatPoints(question.defaultPoints))}',
                              style: textTheme.bodySmall,
                            ),
                          ),
                      ],
                    );
                  },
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
              child: FilledButton(
                onPressed: _picked.isEmpty ? null : () => Navigator.of(context).pop(List<BankQuestion>.of(_picked)),
                child: Text(l10n.addSelected(_picked.length)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Each student's counted score on a quiz.
class QuizResultsScreen extends StatelessWidget {
  const QuizResultsScreen({required this.title, required this.createController, super.key});

  final String title;
  final QuizResultsCubit Function() createController;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => createController()..load(),
    child: Builder(
      builder: (context) {
        final l10n = AppLocalizations.of(context);
        final textTheme = Theme.of(context).textTheme;
        final cubit = context.read<QuizResultsCubit>();
        final loadable = context.watch<QuizResultsCubit>().state;
        return Scaffold(
          appBar: AppBar(title: Text(l10n.quizResults)),
          body: RefreshIndicator(
            onRefresh: cubit.load,
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.pageGutter),
              children: [
                Text(title, style: textTheme.titleMedium),
                const SizedBox(height: AppSpacing.md),
                LoadableView(
                  loadable: loadable,
                  onRetry: cubit.load,
                  builder:
                      (results) =>
                          results.isEmpty
                              ? AppEmptyState(message: l10n.quizResultsEmpty, icon: Icons.groups_outlined)
                              : Column(
                                children: [
                                  for (final result in results) ...[
                                    _ResultRow(result: result),
                                    const SizedBox(height: AppSpacing.sm),
                                  ],
                                ],
                              ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.result});

  final QuizResult result;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final score = result.countedScore;
    return AppCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(result.studentName, style: textTheme.titleMedium),
                Text(l10n.quizAttemptCount(result.submittedAttempts), style: textTheme.bodySmall),
              ],
            ),
          ),
          if (score != null)
            Text(
              '${formatPoints(score)} / ${formatPoints(result.maxPoints)}',
              style: textTheme.titleMedium,
              textDirection: TextDirection.ltr,
            ),
          if (result.passed case final passed?) ...[
            const SizedBox(width: AppSpacing.xs),
            AppStatusChip(
              label: passed ? l10n.quizPassed : l10n.quizNotPassed,
              tone: passed ? StatusTone.success : StatusTone.warning,
            ),
          ],
        ],
      ),
    );
  }
}

/// Runs an editor action and shows its failure, if any.
Future<void> _run(BuildContext context, Future<ApiFailure?> action) async {
  final failure = await action;
  if (failure != null && context.mounted) showFailure(context, failure);
}
