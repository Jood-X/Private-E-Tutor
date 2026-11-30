import 'package:flutter/material.dart';

import '../../../design_system/components/app_choice_pill.dart';
import '../../../design_system/components/app_flow_scaffold.dart';
import '../../../design_system/components/app_text_field.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/quiz_models.dart';

/// Quiz settings form. Returns the settings (the caller saves them); the kind can only be chosen when creating.
class QuizSettingsScreen extends StatefulWidget {
  const QuizSettingsScreen({this.initial, super.key});

  final QuizSettings? initial;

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
  String? _titleError;

  @override
  void dispose() {
    for (final controller in [_title, _instructions, _minutes, _attempts, _passing]) {
      controller.dispose();
    }
    super.dispose();
  }

  int? _int(TextEditingController controller) => int.tryParse(controller.text.trim());

  void _save() {
    if (_title.text.trim().isEmpty) {
      setState(() => _titleError = AppLocalizations.of(context).validationRequired);
      return;
    }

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
