import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../controllers/scheduling_cubits.dart';
import '../models/scheduling_models.dart';
import 'scheduling_widgets.dart';

/// The teacher's weekly teaching hours (saved together) and time off (saved one at a time). Weekly hours only limit
/// what students can ask for; confirmed lessons never move.
class AvailabilityScreen extends StatelessWidget {
  const AvailabilityScreen({required this.createController, super.key});

  final AvailabilityEditorCubit Function() createController;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController()..load(), child: const _AvailabilityView());
}

class _AvailabilityView extends StatelessWidget {
  const _AvailabilityView();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<AvailabilityEditorCubit>();
    final state = context.watch<AvailabilityEditorCubit>().state;

    Future<void> save() async {
      final failure = await cubit.save();
      if (!context.mounted) return;
      if (failure != null) {
        showFailure(context, failure);
      } else {
        showMessage(context, l10n.availabilitySaved);
      }
    }

    return PopScope(
      canPop: !state.dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await confirm(context, message: l10n.availabilityDiscard, confirmLabel: l10n.actionDiscard) &&
            context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.availabilityTitle)),
        body: LoadableView(
          loadable: state.saved,
          onRetry: cubit.load,
          builder: (saved) => _Editor(saved: saved, windows: state.windows),
        ),
        bottomNavigationBar:
            state.saved.value == null
                ? null
                : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.pageGutter,
                      AppSpacing.xs,
                      AppSpacing.pageGutter,
                      AppSpacing.sm,
                    ),
                    child: FilledButton(
                      onPressed: state.dirty && !state.saving ? save : null,
                      child:
                          state.saving
                              ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                              : Text(l10n.availabilitySave),
                    ),
                  ),
                ),
      ),
    );
  }
}

class _Editor extends StatelessWidget {
  const _Editor({required this.saved, required this.windows});

  final TeacherAvailability saved;
  final List<WeeklyWindow> windows;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.pageGutter, AppSpacing.xs, AppSpacing.pageGutter, AppSpacing.xl),
      children: [
        Text(l10n.availabilityHelp, style: textTheme.bodyMedium?.copyWith(color: AppColors.inkMuted)),
        InfoLine(icon: Icons.public, text: l10n.availabilityTimeZone(saved.timeZoneId)),
        const SizedBox(height: AppSpacing.sm),
        for (final day in orderedDays(context)) ...[
          _DayRow(
            day: day,
            windows: [
              for (final window in windows)
                if (window.day == day) window,
            ],
          ),
          const Divider(height: AppSpacing.md),
        ],
        const SizedBox(height: AppSpacing.md),
        _TimeOffSection(timeOff: saved.timeOff),
      ],
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({required this.day, required this.windows});

  final int day;
  final List<WeeklyWindow> windows;

  Future<int?> _pickTime(BuildContext context, int initial, String help) async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
      helpText: help,
    );
    // Windows sit on the quarter hour.
    return time == null ? null : (time.hour * 60 + time.minute) ~/ 15 * 15;
  }

  Future<void> _add(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<AvailabilityEditorCubit>();
    final start = await _pickTime(context, windows.isEmpty ? 16 * 60 : windows.last.end, l10n.availabilityFrom);
    if (start == null || !context.mounted) return;
    final end = await _pickTime(context, (start + 120).clamp(0, 23 * 60 + 45), l10n.availabilityTo);
    if (end == null || !context.mounted) return;
    if (!cubit.addWindow(WeeklyWindow(day: day, start: start, end: end))) {
      showMessage(context, l10n.availabilityInvalidWindow);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<AvailabilityEditorCubit>();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(dayName(context, day), style: Theme.of(context).textTheme.titleSmall),
          ),
        ),
        Expanded(
          child: Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (windows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(l10n.availabilityDayOff, style: const TextStyle(color: AppColors.inkMuted)),
                ),
              for (final window in windows)
                _HoursChip(
                  label: timeRangeLabel(context, window.start, window.end),
                  onRemove: () => cubit.removeWindow(window),
                ),
              IconButton(
                tooltip: l10n.availabilityAdd(dayName(context, day)),
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => _add(context),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TimeOffSection extends StatelessWidget {
  const _TimeOffSection({required this.timeOff});

  final List<TimeOff> timeOff;

  Future<void> _add(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<AvailabilityEditorCubit>();
    final today = DateUtils.dateOnly(DateTime.now());
    final range = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: today.add(const Duration(days: 365)),
      helpText: l10n.timeOffAdd,
    );
    if (range == null || !context.mounted) return;
    final details = await showDialog<({String reason, bool cancelLessons})>(
      context: context,
      builder: (_) => const _TimeOffDialog(),
    );
    if (details == null || !context.mounted) return;
    // Whole days in the device's time zone, end exclusive.
    final end = DateTime(range.end.year, range.end.month, range.end.day + 1);
    final (failure, cancelled) = await cubit.addTimeOff(
      range.start,
      end,
      reason: details.reason,
      cancelCoveredLessons: details.cancelLessons,
    );
    if (!context.mounted) return;
    if (failure != null) {
      showFailure(context, failure);
    } else if (cancelled > 0) {
      showMessage(context, l10n.timeOffCancelledLessons(cancelled));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<AvailabilityEditorCubit>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.timeOffTitle, style: textTheme.titleMedium),
        Text(l10n.timeOffHelp, style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
        const SizedBox(height: AppSpacing.xs),
        for (final item in timeOff) ...[
          AppCard(
            padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.xs, AppSpacing.xxs, AppSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.bookingRange(
                          dateLabel(context, item.start.toLocal()),
                          dateLabel(context, item.end.toLocal().subtract(const Duration(seconds: 1))),
                        ),
                        style: textTheme.bodyLarge,
                      ),
                      if (item.reason case final reason?)
                        Text(reason, style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.actionDelete,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (!await confirm(context, message: l10n.timeOffDeleteConfirm, confirmLabel: l10n.actionDelete)) {
                      return;
                    }
                    final failure = await cubit.deleteTimeOff(item.id);
                    if (failure != null && context.mounted) showFailure(context, failure);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        OutlinedButton.icon(
          icon: const Icon(Icons.beach_access_outlined),
          label: Text(l10n.timeOffAdd),
          onPressed: () => _add(context),
        ),
      ],
    );
  }
}

/// Reason (optional) and whether to cancel the lessons that fall inside the time off (on by default: the teacher
/// won't be there, and students are better told now than at the door).
class _TimeOffDialog extends StatefulWidget {
  const _TimeOffDialog();

  @override
  State<_TimeOffDialog> createState() => _TimeOffDialogState();
}

class _TimeOffDialogState extends State<_TimeOffDialog> {
  final _reason = TextEditingController();
  bool _cancelLessons = true;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.timeOffAdd),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _reason, maxLength: 200, decoration: InputDecoration(labelText: l10n.timeOffReason)),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _cancelLessons,
              onChanged: (value) => setState(() => _cancelLessons = value ?? false),
              title: Text(l10n.timeOffCancelLessons),
              subtitle: Text(l10n.timeOffCancelLessonsHint),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          style: dialogActionStyle,
          onPressed: () => Navigator.pop(context, (reason: _reason.text.trim(), cancelLessons: _cancelLessons)),
          child: Text(l10n.actionSave),
        ),
      ],
    );
  }
}

/// One block of weekly hours with a full-size (48 dp) remove button that says which hours it removes.
/// (Material's chip delete icon is an 18 dp target.)
class _HoursChip extends StatelessWidget {
  const _HoursChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.all(AppRadii.chip)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: AppSpacing.sm),
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: AppColors.primaryStrong,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: AppLocalizations.of(context).availabilityRemove(label),
            icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.primaryStrong),
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}
