import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_result.dart';
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../controllers/scheduling_cubits.dart';
import '../models/scheduling_models.dart';
import 'scheduling_widgets.dart';

/// Request weekly private lessons for one course. Times are the teacher's wall-clock time; nothing is reserved until
/// the teacher approves (design-direction.md, "Booking").
class BookLessonsScreen extends StatelessWidget {
  const BookLessonsScreen({required this.createController, required this.onBooked, super.key});

  final BookLessonsCubit Function() createController;

  /// Called after the request is sent (e.g. go to the schedule).
  final void Function(BuildContext context) onBooked;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController()..load(), child: _BookLessonsView(onBooked: onBooked));
}

class _BookLessonsView extends StatefulWidget {
  const _BookLessonsView({required this.onBooked});

  final void Function(BuildContext context) onBooked;

  @override
  State<_BookLessonsView> createState() => _BookLessonsViewState();
}

class _BookLessonsViewState extends State<_BookLessonsView> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    final result = await context.read<BookLessonsCubit>().submit(note: _note.text);
    if (!mounted || result == null) return;
    switch (result) {
      case ApiSuccess():
        showMessage(context, l10n.bookingSent);
        widget.onBooked(context);
      case ApiError(:final failure):
        showFailure(context, failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<BookLessonsCubit>();
    final state = context.watch<BookLessonsCubit>().state;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.bookLessonsTitle)),
      body: LoadableView(
        loadable: state.context,
        onRetry: cubit.load,
        builder: (booking) => _Form(booking: booking, state: state, note: _note),
      ),
      bottomNavigationBar:
          state.context.value == null || !state.context.value!.availability.isAcceptingStudents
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
                    onPressed: state.canSubmit ? _submit : null,
                    child:
                        state.submitting
                            ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                            : Text(l10n.bookingSend),
                  ),
                ),
              ),
    );
  }
}

class _Form extends StatelessWidget {
  const _Form({required this.booking, required this.state, required this.note});

  final BookingContext booking;
  final BookLessonsState state;
  final TextEditingController note;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<BookLessonsCubit>();
    final availability = booking.availability;

    if (!availability.isAcceptingStudents) {
      return AppEmptyState(message: l10n.bookingNotAccepting, icon: Icons.event_busy_outlined);
    }
    if (availability.windows.isEmpty) {
      return AppEmptyState(message: l10n.bookingNoAvailability, icon: Icons.event_busy_outlined);
    }

    final openDays = BookingRules.openDays(availability.windows, state.durationMinutes);
    final chosenDays = [
      for (final day in orderedDays(context))
        if (state.startByDay.containsKey(day)) day,
    ];

    Widget section(String title, {String? help}) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(header: true, child: Text(title, style: textTheme.titleMedium)),
          if (help != null) Text(help, style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpacing.pageGutter, AppSpacing.xs, AppSpacing.pageGutter, AppSpacing.xl),
      children: [
        Text(booking.course.title, style: textTheme.headlineSmall),
        Text(availability.teacherName, style: textTheme.bodyLarge?.copyWith(color: AppColors.inkMuted)),
        InfoLine(icon: Icons.public, text: l10n.bookingTimeZoneNote(availability.timeZoneId)),

        section(l10n.bookingLength),
        SegmentedButton<int>(
          segments: [
            for (final minutes in BookingRules.durations)
              ButtonSegment(value: minutes, label: Text(durationLabel(l10n, minutes))),
          ],
          selected: {state.durationMinutes},
          onSelectionChanged: (selection) => cubit.setDuration(selection.single),
        ),

        section(l10n.bookingDays, help: l10n.bookingDaysHelp),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final day in orderedDays(context))
              SlotChip(
                label: shortDayName(context, day),
                selected: state.startByDay.containsKey(day),
                unavailableLabel: openDays.contains(day) ? null : l10n.bookingUnavailable,
                onPressed: () => cubit.toggleDay(day),
              ),
          ],
        ),

        for (final day in chosenDays) ...[
          section(l10n.bookingTimesFor(dayName(context, day))),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (final start in BookingRules.startOptions(availability.windows, day, state.durationMinutes))
                SlotChip(
                  label: timeLabel(context, start),
                  selected: state.startByDay[day] == start,
                  unavailableLabel:
                      BookingRules.isBooked(availability.booked, day, start, state.durationMinutes)
                          ? l10n.bookingTaken
                          : null,
                  onPressed: () => cubit.pickStart(day, start),
                ),
            ],
          ),
        ],

        section(l10n.bookingPeriod),
        _PeriodPicker(state: state),

        section(l10n.bookingMode),
        SegmentedButton<LessonMode>(
          segments: [
            for (final mode in LessonMode.values) ButtonSegment(value: mode, label: Text(modeLabel(l10n, mode))),
          ],
          selected: {state.mode},
          onSelectionChanged: (selection) => cubit.setMode(selection.single),
        ),

        section(l10n.bookingNote),
        TextField(
          controller: note,
          maxLength: 500,
          maxLines: 3,
          minLines: 2,
          decoration: InputDecoration(labelText: l10n.bookingNoteLabel),
        ),

        const SizedBox(height: AppSpacing.sm),
        _Summary(state: state),
      ],
    );
  }
}

class _PeriodPicker extends StatelessWidget {
  const _PeriodPicker({required this.state});

  final BookLessonsState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<BookLessonsCubit>();
    final today = DateUtils.dateOnly(DateTime.now());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.event_outlined),
          label: Text(l10n.bookingStartsOn(dateLabel(context, state.startDate))),
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: state.startDate,
              firstDate: today,
              lastDate: today.add(const Duration(days: 180)),
            );
            if (picked != null) cubit.setStartDate(picked);
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Expanded(child: Text(l10n.bookingWeeks(state.weeks), style: Theme.of(context).textTheme.bodyLarge)),
            IconButton.outlined(
              tooltip: l10n.bookingFewerWeeks,
              onPressed: state.weeks > 1 ? () => cubit.setWeeks(state.weeks - 1) : null,
              icon: const Icon(Icons.remove),
            ),
            const SizedBox(width: AppSpacing.xs),
            IconButton.outlined(
              tooltip: l10n.bookingMoreWeeks,
              onPressed: state.weeks < BookingRules.maxWeeks ? () => cubit.setWeeks(state.weeks + 1) : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        Text(
          l10n.bookingEndsOn(dateLabel(context, state.endDate)),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.inkMuted),
        ),
      ],
    );
  }
}

/// The first lesson in the device's time, or null when it reads the same as the teacher's time.
DateTime? _localIfDifferent(DateTime? firstUtc, SlotChoice slot) {
  if (firstUtc == null) return null;
  final local = firstUtc.toLocal();
  final same = local.weekday % 7 == slot.day && local.hour * 60 + local.minute == slot.start;
  return same ? null : local;
}

class _Summary extends StatelessWidget {
  const _Summary({required this.state});

  final BookLessonsState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final slots = state.slots;
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: const BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.all(AppRadii.card)),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.bookingPerWeek(slots.length), style: textTheme.titleMedium),
              for (final slot in slots) ...[
                Text(
                  '${dayName(context, slot.day)} · '
                  '${timeRangeLabel(context, slot.start, slot.start + slot.durationMinutes)}',
                  style: textTheme.bodyMedium,
                ),
                // When the student's own clock differs from the teacher's, say what time it is for them.
                if (_localIfDifferent(state.firstStarts[slot.day], slot) case final local?)
                  Text(
                    l10n.bookingYourTime(
                      '${dayName(context, local.weekday % 7)} · '
                      '${timeRangeLabel(context, local.hour * 60 + local.minute, local.hour * 60 + local.minute + slot.durationMinutes)}',
                    ),
                    style: textTheme.bodySmall?.copyWith(color: AppColors.primaryStrong),
                  ),
              ],
              if (slots.isNotEmpty) Text(l10n.bookingTotal(state.lessonCount), style: textTheme.bodyMedium),
              const SizedBox(height: AppSpacing.xs),
              InfoLine(icon: Icons.info_outline, text: l10n.bookingNothingReserved, color: AppColors.primaryStrong),
            ],
          ),
        ),
      ),
    );
  }
}
