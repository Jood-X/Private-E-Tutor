import 'package:flutter/material.dart';

import '../../../design_system/components/app_flow_scaffold.dart';
import '../../../design_system/components/app_text_field.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../quizzes/models/quiz_models.dart' show formatPoints;
import '../models/assignment_models.dart';
import 'assignment_widgets.dart';

/// Assignment settings form. Returns the settings; the caller saves them.
class AssignmentSettingsScreen extends StatefulWidget {
  const AssignmentSettingsScreen({this.initial, super.key});

  final AssignmentSettings? initial;

  @override
  State<AssignmentSettingsScreen> createState() => _AssignmentSettingsScreenState();
}

class _AssignmentSettingsScreenState extends State<AssignmentSettingsScreen> {
  late final _title = TextEditingController(text: widget.initial?.title);
  late final _instructions = TextEditingController(text: widget.initial?.instructions);
  late final _points = TextEditingController(text: formatPoints(widget.initial?.maxPoints ?? 10));
  late DateTime? _due = widget.initial?.dueAt?.toLocal();
  String? _titleError;
  String? _pointsError;

  @override
  void dispose() {
    for (final controller in [_title, _instructions, _points]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final initial = _due ?? now.add(const Duration(days: 7));
    final date = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now) ? now : initial,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 730)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_due ?? DateTime(0, 1, 1, 23, 59)),
    );
    if (time == null || !mounted) return;
    setState(() => _due = DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  void _save() {
    final l10n = AppLocalizations.of(context);
    final points = double.tryParse(_points.text.trim().replaceAll(',', '.'));
    setState(() {
      _titleError = _title.text.trim().isEmpty ? l10n.validationRequired : null;
      _pointsError =
          points == null || points <= 0 || points > AssignmentLimits.maxPoints ? l10n.validationMaxPoints : null;
    });
    if (_titleError != null || _pointsError != null) return;

    Navigator.of(context).pop(
      AssignmentSettings(
        title: _title.text,
        instructions: _instructions.text,
        maxPoints: points!,
        dueAt: _due?.toUtc(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final due = _due;
    return AppFlowScaffold(
      title: widget.initial == null ? l10n.newAssignment : l10n.assignmentSettings,
      primaryAction: AppPrimaryButton(label: l10n.actionSave, onPressed: _save),
      children: [
        AppTextField(
          label: l10n.fieldAssignmentTitle,
          controller: _title,
          error: _titleError,
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(l10n.fieldInstructions, style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs - 2),
        TextField(
          controller: _instructions,
          minLines: 3,
          maxLines: 10,
          maxLength: 4000,
          keyboardType: TextInputType.multiline,
          decoration: const InputDecoration(counterText: ''),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(
          label: l10n.fieldMaxPoints,
          controller: _points,
          error: _pointsError,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(l10n.fieldDueDate, style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xxs),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickDue,
                icon: const Icon(Icons.event_outlined),
                label: Text(due == null ? l10n.chooseDueDate : formatDateTime(context, due.toUtc())),
              ),
            ),
            if (due != null)
              IconButton(
                tooltip: l10n.clearDueDate,
                onPressed: () => setState(() => _due = null),
                icon: const Icon(Icons.close_rounded),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(l10n.dueDateHelp, style: textTheme.bodySmall),
      ],
    );
  }
}
