import 'package:flutter/material.dart';

import '../../../core/api/api_result.dart';
import '../../../design_system/components/app_choice_pill.dart';
import '../../../design_system/components/app_flow_scaffold.dart';
import '../../../design_system/components/app_text_field.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../models/quiz_models.dart';

/// Creates or edits a multiple-choice question. Returns the draft; the caller saves it.
class QuestionFormScreen extends StatefulWidget {
  const QuestionFormScreen({this.initial, this.loadTopics, this.createTopic, super.key});

  final BankQuestion? initial;

  /// The course's topics; without it the topic field is hidden.
  final Future<ApiResult<List<Topic>>> Function()? loadTopics;
  final Future<ApiResult<Topic>> Function(String name)? createTopic;

  @override
  State<QuestionFormScreen> createState() => _QuestionFormScreenState();
}

class _OptionField {
  _OptionField(String text, this.isCorrect) : controller = TextEditingController(text: text);

  final TextEditingController controller;
  bool isCorrect;
}

class _QuestionFormScreenState extends State<QuestionFormScreen> {
  static const _minOptions = 2;
  static const _maxOptions = 6;

  late QuestionType _type = widget.initial?.type ?? QuestionType.singleChoice;
  late final _stem = TextEditingController(text: widget.initial?.stem);
  late final _explanation = TextEditingController(text: widget.initial?.explanation);
  late final _points = TextEditingController(text: formatPoints(widget.initial?.defaultPoints ?? 1));
  late final List<_OptionField> _options = [
    for (final option in widget.initial?.options ?? const <BankOption>[]) _OptionField(option.text, option.isCorrect),
  ];
  String? _stemError;
  String? _pointsError;
  String? _optionsError;
  late String? _topicId = widget.initial?.topicId;
  late String _difficulty = widget.initial?.difficulty ?? 'Medium';
  List<Topic>? _topics;
  bool _topicsFailed = false;

  @override
  void initState() {
    super.initState();
    if (_options.isEmpty) _options.addAll([_OptionField('', true), _OptionField('', false)]);
    _loadTopics();
  }

  Future<void> _loadTopics() async {
    final load = widget.loadTopics;
    if (load == null) return;
    final result = await load();
    if (!mounted) return;
    setState(() {
      switch (result) {
        case ApiSuccess(:final value):
          _topics = value;
        case ApiError():
          _topicsFailed = true;
      }
    });
  }

  Future<void> _newTopic() async {
    final l10n = AppLocalizations.of(context);
    final name = await askForText(
      context,
      title: l10n.topicNew,
      label: l10n.fieldTopicName,
      confirmLabel: l10n.actionAdd,
    );
    if (name == null || !mounted) return;
    final result = await widget.createTopic!(name);
    if (!mounted) return;
    switch (result) {
      case ApiSuccess(:final value):
        setState(() {
          _topics = [...?_topics, value];
          _topicId = value.id;
        });
      case ApiError(:final failure):
        showFailure(context, failure);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_type == QuestionType.trueFalse) _fillTrueFalse();
  }

  @override
  void dispose() {
    for (final controller in [_stem, _explanation, _points, for (final option in _options) option.controller]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _setType(QuestionType type) {
    setState(() {
      _type = type;
      _optionsError = null;
      if (type == QuestionType.trueFalse) {
        _fillTrueFalse();
      } else if (type == QuestionType.singleChoice) {
        // Keep only the first correct option.
        var seen = false;
        for (final option in _options) {
          option.isCorrect = option.isCorrect && !seen;
          seen = seen || option.isCorrect;
        }
      }
    });
  }

  /// True/false always has the two fixed options; the correct one is kept when it already exists.
  void _fillTrueFalse() {
    final l10n = AppLocalizations.of(context);
    final trueIsCorrect = _options.isEmpty || _options.first.isCorrect;
    while (_options.length > 2) {
      _options.removeLast().controller.dispose();
    }
    _options[0]
      ..controller.text = l10n.optionTrue
      ..isCorrect = trueIsCorrect;
    _options[1]
      ..controller.text = l10n.optionFalse
      ..isCorrect = !trueIsCorrect;
  }

  void _toggleCorrect(int index) {
    setState(() {
      _optionsError = null;
      if (_type == QuestionType.multipleChoice) {
        _options[index].isCorrect = !_options[index].isCorrect;
      } else {
        for (final (i, option) in _options.indexed) {
          option.isCorrect = i == index;
        }
      }
    });
  }

  void _save() {
    final l10n = AppLocalizations.of(context);
    final points = double.tryParse(_points.text.trim().replaceAll(',', '.'));
    final filled = _options.every((option) => option.controller.text.trim().isNotEmpty);
    final correct = _options.where((option) => option.isCorrect).length;
    setState(() {
      _stemError = _stem.text.trim().isEmpty ? l10n.validationRequired : null;
      _pointsError = points == null || points <= 0 || points > 1000 ? l10n.validationPoints : null;
      _optionsError =
          !filled
              ? l10n.validationOptionsFilled
              : correct == 0
              ? l10n.validationOptionsCorrect
              : null;
    });
    if (_stemError != null || _pointsError != null || _optionsError != null) return;

    Navigator.of(context).pop(
      QuestionDraft(
        type: _type,
        stem: _stem.text,
        explanation: _explanation.text,
        points: points!,
        options: [for (final option in _options) BankOption(text: option.controller.text, isCorrect: option.isCorrect)],
        topicId: _topicId,
        unitId: widget.initial?.unitId,
        lessonId: widget.initial?.lessonId,
        difficulty: _difficulty,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final fixed = _type == QuestionType.trueFalse;
    final multiple = _type == QuestionType.multipleChoice;

    return AppFlowScaffold(
      title: widget.initial == null ? l10n.newQuestion : l10n.editQuestion,
      subtitle: widget.initial?.isLocked ?? false ? l10n.questionLockedHint : null,
      primaryAction: AppPrimaryButton(label: l10n.actionSave, onPressed: _save),
      children: [
        Text(l10n.questionType, style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final (type, label) in [
              (QuestionType.singleChoice, l10n.typeSingleChoice),
              (QuestionType.multipleChoice, l10n.typeMultipleChoice),
              (QuestionType.trueFalse, l10n.typeTrueFalse),
            ])
              AppChoicePill(label: label, selected: _type == type, onPressed: () => _setType(type)),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(l10n.questionDifficulty, style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final (value, label) in [
              ('Easy', l10n.difficultyEasy),
              ('Medium', l10n.difficultyMedium),
              ('Hard', l10n.difficultyHard),
            ])
              AppChoicePill(
                label: label,
                selected: _difficulty == value,
                onPressed: () => setState(() => _difficulty = value),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(label: l10n.fieldQuestion, controller: _stem, error: _stemError),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(
          label: l10n.fieldPoints,
          controller: _points,
          error: _pointsError,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        if (widget.loadTopics != null) ...[const SizedBox(height: AppSpacing.lg), _topicField(l10n, textTheme)],
        const SizedBox(height: AppSpacing.lg),
        Text(l10n.fieldOptions, style: textTheme.titleSmall),
        Text(multiple ? l10n.markCorrectMany : l10n.markCorrectOne, style: textTheme.bodySmall),
        const SizedBox(height: AppSpacing.xs),
        for (final (index, option) in _options.indexed) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                // Lines the button up with the field under the label.
                padding: const EdgeInsets.only(top: AppSpacing.md + AppSpacing.sm),
                child: IconButton(
                  tooltip: l10n.markCorrect,
                  isSelected: option.isCorrect,
                  onPressed: () => _toggleCorrect(index),
                  icon: Icon(
                    multiple ? Icons.check_box_outline_blank_rounded : Icons.radio_button_unchecked_rounded,
                    color: AppColors.inkMuted,
                  ),
                  selectedIcon: Icon(
                    multiple ? Icons.check_box_rounded : Icons.check_circle_rounded,
                    color: AppColors.success,
                  ),
                ),
              ),
              Expanded(
                child: AppTextField(label: l10n.optionLabel(index + 1), controller: option.controller, enabled: !fixed),
              ),
              if (!fixed && _options.length > _minOptions)
                Padding(
                  // Lines the button up with the field under the label.
                  padding: const EdgeInsets.only(top: AppSpacing.md + AppSpacing.sm),
                  child: IconButton(
                    tooltip: l10n.removeOption,
                    onPressed:
                        () => setState(() {
                          _options.removeAt(index).controller.dispose();
                          if (!multiple && _options.every((item) => !item.isCorrect)) _options.first.isCorrect = true;
                        }),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (_optionsError case final error?)
          Semantics(liveRegion: true, child: Text(error, style: textTheme.bodySmall?.copyWith(color: AppColors.error))),
        if (!fixed && _options.length < _maxOptions)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => setState(() => _options.add(_OptionField('', false))),
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.addOption),
            ),
          ),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(label: l10n.fieldExplanation, helper: l10n.fieldExplanationHelp, controller: _explanation),
      ],
    );
  }

  /// Topic picker with "New topic". Until the topics load (or if they fail) the current topic stays selected.
  Widget _topicField(AppLocalizations l10n, TextTheme textTheme) {
    final topics = _topics;
    final known = topics?.any((topic) => topic.id == _topicId) ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String?>(
          value: _topicId,
          isExpanded: true,
          decoration: InputDecoration(labelText: l10n.fieldTopic, helperText: l10n.topicHelp, helperMaxLines: 3),
          onChanged: topics == null ? null : (value) => setState(() => _topicId = value),
          items: [
            DropdownMenuItem(value: null, child: Text(l10n.topicNone)),
            for (final topic in topics ?? const <Topic>[])
              DropdownMenuItem(value: topic.id, child: Text(topic.name, overflow: TextOverflow.ellipsis)),
            if (_topicId != null && !known)
              DropdownMenuItem(
                value: _topicId,
                child: Text(widget.initial?.topicName ?? '', overflow: TextOverflow.ellipsis),
              ),
          ],
        ),
        if (_topicsFailed)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(l10n.topicsUnavailable, style: textTheme.bodySmall?.copyWith(color: AppColors.error)),
          )
        else if (widget.createTopic != null && topics != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _newTopic,
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.topicNew),
            ),
          ),
      ],
    );
  }
}
