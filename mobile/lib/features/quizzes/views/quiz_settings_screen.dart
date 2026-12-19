import 'package:flutter/material.dart';

import '../../../design_system/components/app_choice_pill.dart';
import '../../../design_system/components/app_flow_scaffold.dart';
import '../../../design_system/components/app_text_field.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../assignments/views/assignment_widgets.dart' show formatDateTime;
import '../models/quiz_models.dart';

/// Quiz settings form. Returns the settings (the caller saves them); the kind can only be chosen when creating.
class QuizSettingsScreen extends StatefulWidget {
  const QuizSettingsScreen({this.initial, this.lessons = const [], super.key});

  final QuizSettings? initial;

  /// Lessons the quiz can belong to (course outline order).
  final List<LessonOption> lessons;

  @override
  State<QuizSettingsScreen> createState() => _QuizSettingsScreenState();
}

class _QuizSettingsScreenState extends State<QuizSettingsScreen> {
  late AssessmentKind _kind = widget.initial?.kind ?? AssessmentKind.quiz;
  late final _title = TextEditingController(text: widget.initial?.title);
  late final _instructions = TextEditingController(text: widget.initial?.instructions);
  late final _minutes = TextEditingController(text: widget.initial?.timeLimitMinutes?.toString());
  late final _attempts = TextEditingController(text: widget.initial?.maxAttempts?.toString());
  late final _passing = TextEditingController(text: widget.initial?.passingPercent?.round().toString());
  late ReviewPolicy _review = widget.initial?.reviewPolicy ?? ReviewPolicy.afterSubmit;
  late bool _shuffleQuestions = widget.initial?.shuffleQuestions ?? false;
  late bool _shuffleOptions = widget.initial?.shuffleOptions ?? true;
  late String? _lessonId = widget.initial?.lessonId;
  late DateTime? _opens = widget.initial?.availableFrom?.toLocal();
  late DateTime? _due = widget.initial?.dueAt?.toLocal();
  late AttemptScoring _scoring = widget.initial?.attemptScoring ?? AttemptScoring.highest;
  String? _titleError;
  String? _dueError;

  @override
  void dispose() {
    for (final controller in [_title, _instructions, _minutes, _attempts, _passing]) {
      controller.dispose();
    }
    super.dispose();
  }

  int? _int(TextEditingController controller) => int.tryParse(controller.text.trim());

  void _save() {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _titleError = _title.text.trim().isEmpty ? l10n.validationRequired : null;
      _dueError = _opens != null && _due != null && !_due!.isAfter(_opens!) ? l10n.quizDueAfterOpens : null;
    });
    if (_titleError != null || _dueError != null) return;
    final lesson = widget.lessons.where((item) => item.id == _lessonId).firstOrNull;

    Navigator.of(context).pop(
      QuizSettings(
        kind: _kind,
        title: _title.text,
        instructions: _instructions.text,
        timeLimitMinutes: _int(_minutes)?.clamp(1, 600),
        maxAttempts: _int(_attempts)?.clamp(1, 255),
        passingPercent: _int(_passing)?.clamp(0, 100).toDouble(),
        reviewPolicy: _review,
        shuffleQuestions: _shuffleQuestions,
        shuffleOptions: _shuffleOptions,
        // A lesson that no longer exists in the list keeps the saved link.
        lessonId: lesson?.id ?? (widget.lessons.isEmpty ? _lessonId : null),
        unitId: lesson?.unitId ?? (widget.lessons.isEmpty ? widget.initial?.unitId : null),
        availableFrom: _opens,
        dueAt: _due,
        attemptScoring: _scoring,
      ),
    );
  }

  /// Date, then time, in the device's time zone. Null when cancelled.
  Future<DateTime?> _pickDateTime(DateTime? current) async {
    final now = DateTime.now();
    final start = current ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (date == null || !mounted) return null;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Widget _dateRow({
    required String label,
    required String emptyLabel,
    required DateTime? value,
    required ValueChanged<DateTime?> onChanged,
    String? error,
  }) {
    final l10n = AppLocalizations.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.event_outlined),
      title: Text(label),
      subtitle: Text(
        error ?? (value == null ? emptyLabel : formatDateTime(context, value.toUtc())),
        style: error == null ? null : const TextStyle(color: AppColors.error),
      ),
      onTap: () async {
        final picked = await _pickDateTime(value);
        if (picked != null) onChanged(picked);
      },
      trailing:
          value == null
              ? null
              : IconButton(
                tooltip: l10n.actionClear,
                icon: const Icon(Icons.close_rounded),
                onPressed: () => onChanged(null),
              ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AppFlowScaffold(
      title: widget.initial == null ? l10n.newQuiz : l10n.quizSettings,
      primaryAction: AppPrimaryButton(label: l10n.actionSave, onPressed: _save),
      children: [
        if (widget.initial == null) ...[
          Text(l10n.quizKind, style: textTheme.titleSmall),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              AppChoicePill(
                label: l10n.kindQuiz,
                selected: _kind == AssessmentKind.quiz,
                onPressed: () => setState(() => _kind = AssessmentKind.quiz),
              ),
              AppChoicePill(
                label: l10n.kindExam,
                selected: _kind == AssessmentKind.exam,
                onPressed: () => setState(() => _kind = AssessmentKind.exam),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        AppTextField(
          label: l10n.fieldQuizTitle,
          controller: _title,
          error: _titleError,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(label: l10n.fieldInstructions, controller: _instructions, textInputAction: TextInputAction.next),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(label: l10n.fieldTimeLimit, controller: _minutes, keyboardType: TextInputType.number),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(label: l10n.fieldMaxAttempts, controller: _attempts, keyboardType: TextInputType.number),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(label: l10n.fieldPassingPercent, controller: _passing, keyboardType: TextInputType.number),
        const SizedBox(height: AppSpacing.lg),
        Text(l10n.quizCountedAttempt, style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            AppChoicePill(
              label: l10n.quizCountBest,
              selected: _scoring == AttemptScoring.highest,
              onPressed: () => setState(() => _scoring = AttemptScoring.highest),
            ),
            AppChoicePill(
              label: l10n.quizCountLatest,
              selected: _scoring == AttemptScoring.latest,
              onPressed: () => setState(() => _scoring = AttemptScoring.latest),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(l10n.quizLessonLabel, style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xxs),
        Text(l10n.quizLessonHelp, style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
        const SizedBox(height: AppSpacing.xs),
        DropdownButtonFormField<String?>(
          value: widget.lessons.any((lesson) => lesson.id == _lessonId) ? _lessonId : null,
          isExpanded: true,
          items: [
            DropdownMenuItem(value: null, child: Text(l10n.quizNoLesson)),
            for (final lesson in widget.lessons)
              DropdownMenuItem(
                value: lesson.id,
                child: Text('${lesson.unitTitle} · ${lesson.title}', overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) => setState(() => _lessonId = value),
        ),
        const SizedBox(height: AppSpacing.md),
        _dateRow(
          label: l10n.quizOpens,
          emptyLabel: l10n.quizOpensAnyTime,
          value: _opens,
          onChanged: (value) => setState(() => _opens = value),
        ),
        _dateRow(
          label: l10n.fieldDueDate,
          emptyLabel: l10n.quizNoDueDate,
          value: _due,
          error: _dueError,
          onChanged: (value) => setState(() => _due = value),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(l10n.fieldReviewPolicy, style: textTheme.titleSmall),
        for (final (policy, label) in [
          (ReviewPolicy.afterSubmit, l10n.reviewAfterSubmit),
          (ReviewPolicy.never, l10n.reviewNever),
        ])
          RadioListTile<ReviewPolicy>(
            value: policy,
            groupValue: _review,
            onChanged: (value) => setState(() => _review = value ?? _review),
            title: Text(label),
            contentPadding: EdgeInsets.zero,
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.shuffleQuestions),
          value: _shuffleQuestions,
          onChanged: (value) => setState(() => _shuffleQuestions = value),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.shuffleOptions),
          value: _shuffleOptions,
          onChanged: (value) => setState(() => _shuffleOptions = value),
        ),
      ],
    );
  }
}
