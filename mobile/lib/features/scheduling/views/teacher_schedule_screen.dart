import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../controllers/scheduling_cubits.dart';
import '../models/scheduling_models.dart';
import 'scheduling_widgets.dart';
import 'student_schedule_screen.dart' show openMeeting;

/// The teacher's Schedule tab: lesson requests (pending first) and upcoming lessons; availability from the app bar.
class TeacherScheduleScreen extends StatelessWidget {
  const TeacherScheduleScreen({
    required this.createSessions,
    required this.createInbox,
    required this.onOpenAvailability,
    super.key,
  });

  final TeacherSessionsCubit Function() createSessions;
  final BookingInboxCubit Function() createInbox;
  final void Function(BuildContext context) onOpenAvailability;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.scheduleTitle),
          actions: [
            IconButton(
              tooltip: l10n.availabilityTitle,
              icon: const Icon(Icons.edit_calendar_outlined),
              onPressed: () => onOpenAvailability(context),
            ),
          ],
          bottom: TabBar(tabs: [Tab(text: l10n.tabLessonRequests), Tab(text: l10n.tabUpcoming)]),
        ),
        body: TabBarView(
          children: [
            BlocProvider(create: (_) => createInbox()..load(), child: const _Inbox()),
            BlocProvider(create: (_) => createSessions()..load(), child: const _Sessions()),
          ],
        ),
      ),
    );
  }
}

class _Inbox extends StatelessWidget {
  const _Inbox();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<BookingInboxCubit>();
    final state = context.watch<BookingInboxCubit>().state;

    return RefreshIndicator(
      onRefresh: cubit.load,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.pageGutter),
        children: [
          LoadableView(
            loadable: state,
            onRetry: cubit.load,
            builder: (requests) {
              if (requests.isEmpty) {
                return AppEmptyState(message: l10n.lessonRequestsEmptyTeacher, icon: Icons.inbox_outlined);
              }
              final ordered = [
                ...requests.where((item) => item.status == BookingStatus.pending),
                ...requests.where((item) => item.status != BookingStatus.pending),
              ];
              return Column(
                children: [
                  for (final request in ordered) ...[
                    _RequestCard(request: request),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.request});

  final BookingRequest request;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<BookingInboxCubit>();
    final pending = request.status == BookingStatus.pending;

    Future<void> reject() async {
      final note = await askForText(
        context,
        title: l10n.actionReject,
        label: l10n.decisionNoteLabel,
        confirmLabel: l10n.actionReject,
        allowEmpty: true,
      );
      if (note == null) return;
      final failure = await cubit.reject(request.id, note: note);
      if (failure != null && context.mounted) showFailure(context, failure);
    }

    Future<void> approve() async {
      final choice = await showModalBottomSheet<_Approval>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _ApproveSheet(request: request),
      );
      if (choice == null || !context.mounted) return;
      final failure = await cubit.approve(
        request.id,
        choice.slotIds,
        meetingUrl: choice.meetingUrl,
        location: choice.location,
      );
      if (!context.mounted) return;
      if (failure != null) {
        showFailure(context, failure);
      } else {
        showMessage(context, l10n.bookingApprovedMessage);
      }
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Side by side when they fit; the status moves under the name with large text.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            children: [
              Text(request.studentName, style: textTheme.titleMedium),
              bookingStatusChip(l10n, request.status),
            ],
          ),
          Text(request.courseTitle, style: textTheme.bodyMedium),
          const SizedBox(height: AppSpacing.xs),
          for (final slot in request.slots)
            InfoLine(
              icon:
                  slot.hasConflict && pending
                      ? Icons.warning_amber_rounded
                      : (slot.approved ? Icons.check_circle_outline : Icons.schedule),
              text:
                  slot.hasConflict && pending ? l10n.slotConflict(slotLabel(context, slot)) : slotLabel(context, slot),
              color: slot.hasConflict && pending ? AppColors.accentText : (slot.approved ? AppColors.success : null),
            ),
          InfoLine(
            icon: Icons.date_range_outlined,
            text: l10n.bookingRange(dateLabel(context, request.startDate), dateLabel(context, request.endDate)),
          ),
          InfoLine(
            icon: request.mode == LessonMode.online ? Icons.videocam_outlined : Icons.place_outlined,
            text: modeLabel(l10n, request.mode),
          ),
          if (request.status == BookingStatus.approved)
            InfoLine(icon: Icons.event_available_outlined, text: l10n.bookingSessionCount(request.sessionCount)),
          if (request.studentNote case final note?) ...[
            const SizedBox(height: AppSpacing.xs),
            Text('“$note”', style: textTheme.bodyLarge),
          ],
          if (pending) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(child: OutlinedButton(onPressed: reject, child: Text(l10n.actionReject))),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: FilledButton(onPressed: approve, child: Text(l10n.actionApprove))),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Approval {
  const _Approval(this.slotIds, this.meetingUrl, this.location);

  final List<String> slotIds;
  final String? meetingUrl;
  final String? location;
}

/// Choose which weekly lessons to approve (clashing ones start unticked) and where they happen.
class _ApproveSheet extends StatefulWidget {
  const _ApproveSheet({required this.request});

  final BookingRequest request;

  @override
  State<_ApproveSheet> createState() => _ApproveSheetState();
}

class _ApproveSheetState extends State<_ApproveSheet> {
  late final Set<String> _chosen = {
    for (final slot in widget.request.slots)
      if (!slot.hasConflict) slot.id,
  };
  final _place = TextEditingController();
  String? _placeError;

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  void _confirm() {
    final l10n = AppLocalizations.of(context);
    final online = widget.request.mode == LessonMode.online;
    final text = _place.text.trim();
    if (online && text.isNotEmpty) {
      final uri = Uri.tryParse(text);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        setState(() => _placeError = l10n.meetingLinkInvalid);
        return;
      }
    }
    Navigator.pop(
      context,
      _Approval(_chosen.toList(), online && text.isNotEmpty ? text : null, !online && text.isNotEmpty ? text : null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final online = widget.request.mode == LessonMode.online;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.pageGutter, 0, AppSpacing.pageGutter, AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l10n.approveTitle, style: textTheme.titleLarge),
              Text(l10n.approveHelp, style: textTheme.bodyMedium?.copyWith(color: AppColors.inkMuted)),
              const SizedBox(height: AppSpacing.xs),
              for (final slot in widget.request.slots)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _chosen.contains(slot.id),
                  onChanged: (value) => setState(() => value == true ? _chosen.add(slot.id) : _chosen.remove(slot.id)),
                  title: Text(slotLabel(context, slot)),
                  subtitle:
                      slot.hasConflict
                          ? Text(l10n.slotConflictShort, style: const TextStyle(color: AppColors.accentText))
                          : null,
                ),
              const SizedBox(height: AppSpacing.xs),
              TextField(
                controller: _place,
                keyboardType: online ? TextInputType.url : TextInputType.text,
                maxLength: online ? 500 : 300,
                decoration: InputDecoration(
                  labelText: online ? l10n.meetingLinkLabel : l10n.locationLabel,
                  helperText: online ? l10n.meetingLinkHelp : null,
                  errorText: _placeError,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton(
                onPressed: _chosen.isEmpty ? null : _confirm,
                child: Text(l10n.approveSelected(_chosen.length)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sessions extends StatelessWidget {
  const _Sessions();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<TeacherSessionsCubit>();
    final state = context.watch<TeacherSessionsCubit>().state;

    Future<void> cancel(LessonSession session) async {
      final reason = await askForText(
        context,
        title: l10n.sessionCancelTitle,
        label: l10n.sessionReasonLabel,
        confirmLabel: l10n.sessionCancelAction,
        allowEmpty: true,
      );
      if (reason == null) return;
      final failure = await cubit.cancel(session.id, reason: reason);
      if (!context.mounted) return;
      if (failure != null) {
        showFailure(context, failure);
      } else {
        showMessage(context, l10n.sessionCancelledMessage);
      }
    }

    Future<void> reschedule(LessonSession session) async {
      final current = session.start.toLocal();
      final today = DateUtils.dateOnly(DateTime.now());
      final date = await showDatePicker(
        context: context,
        initialDate: current.isBefore(today) ? today : current,
        firstDate: today,
        lastDate: today.add(const Duration(days: 365)),
        helpText: l10n.rescheduleTitle,
      );
      if (date == null || !context.mounted) return;
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(current),
        helpText: l10n.rescheduleTitle,
      );
      if (time == null || !context.mounted) return;
      // Lessons sit on the quarter hour.
      final minutes = (time.hour * 60 + time.minute) ~/ 15 * 15;
      final start = DateTime(date.year, date.month, date.day, minutes ~/ 60, minutes % 60);
      final failure = await cubit.reschedule(session.id, start);
      if (!context.mounted) return;
      if (failure != null) {
        showFailure(context, failure);
      } else {
        showMessage(context, l10n.sessionRescheduledMessage(dayHeading(context, start), clockLabel(context, start)));
      }
    }

    return RefreshIndicator(
      onRefresh: cubit.load,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.pageGutter),
        children: [
          LoadableView(
            loadable: state,
            onRetry: cubit.load,
            builder:
                (sessions) =>
                    sessions.isEmpty
                        ? AppEmptyState(message: l10n.sessionsEmptyTeacher, icon: Icons.event_available_outlined)
                        : SessionDayList(
                          sessions: sessions,
                          cardFor:
                              (session) => SessionCard(
                                session: session,
                                otherPerson: session.studentName,
                                actions: [
                                  if (session.canCancel)
                                    TextButton(
                                      style: compactTextStyle,
                                      onPressed: () => cancel(session),
                                      child: Text(l10n.sessionCancelAction),
                                    ),
                                  if (session.canReschedule)
                                    OutlinedButton(
                                      style: compactOutlinedStyle,
                                      onPressed: () => reschedule(session),
                                      child: Text(l10n.sessionRescheduleAction),
                                    ),
                                  if (session.meetingUrl case final url?)
                                    FilledButton.tonalIcon(
                                      style: compactFilledStyle,
                                      icon: const Icon(Icons.videocam_outlined),
                                      onPressed: () => openMeeting(context, url),
                                      label: Text(l10n.sessionJoin),
                                    ),
                                ],
                              ),
                        ),
          ),
        ],
      ),
    );
  }
}
