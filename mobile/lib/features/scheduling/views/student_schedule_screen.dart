import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/routes.dart';
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../controllers/scheduling_cubits.dart';
import '../models/scheduling_models.dart';
import 'scheduling_widgets.dart';

/// Opens a meeting link outside the app; only https links are accepted (the server enforces it too).
Future<void> openMeeting(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  final opened = uri != null && uri.scheme == 'https' && await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!opened && context.mounted) showMessage(context, AppLocalizations.of(context).meetingLinkFailed);
}

/// The student's Schedule tab: upcoming lessons (device time) and lesson requests.
class StudentScheduleScreen extends StatelessWidget {
  const StudentScheduleScreen({required this.createSessions, required this.createRequests, super.key});

  final StudentSessionsCubit Function() createSessions;
  final MyBookingRequestsCubit Function() createRequests;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.scheduleTitle),
          bottom: TabBar(tabs: [Tab(text: l10n.tabUpcoming), Tab(text: l10n.tabLessonRequests)]),
        ),
        body: TabBarView(
          children: [
            BlocProvider(create: (_) => createSessions()..load(), child: const _Sessions()),
            BlocProvider(create: (_) => createRequests()..load(), child: const _Requests()),
          ],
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
    final cubit = context.read<StudentSessionsCubit>();
    final state = context.watch<StudentSessionsCubit>().state;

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
                        ? AppEmptyState(message: l10n.sessionsEmptyStudent, icon: Icons.event_available_outlined)
                        : SessionDayList(
                          sessions: sessions,
                          cardFor:
                              (session) => SessionCard(
                                session: session,
                                otherPerson: session.teacherName,
                                actions: [
                                  if (session.canCancel)
                                    TextButton(
                                      style: compactTextStyle,
                                      onPressed: () => cancel(session),
                                      child: Text(l10n.sessionCancelAction),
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
          if (state.value?.isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Text(
                l10n.sessionCancelPolicy,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.inkMuted),
              ),
            ),
        ],
      ),
    );
  }
}

class _Requests extends StatelessWidget {
  const _Requests();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<MyBookingRequestsCubit>();
    final state = context.watch<MyBookingRequestsCubit>().state;

    return RefreshIndicator(
      onRefresh: cubit.load,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.pageGutter),
        children: [
          LoadableView(
            loadable: state,
            onRetry: cubit.load,
            builder:
                (requests) =>
                    requests.isEmpty
                        ? AppEmptyState(message: l10n.lessonRequestsEmptyStudent, icon: Icons.inbox_outlined)
                        : Column(
                          children: [
                            for (final request in requests) ...[
                              _MyRequestCard(request: request),
                              const SizedBox(height: AppSpacing.sm),
                            ],
                          ],
                        ),
          ),
        ],
      ),
    );
  }
}

class _MyRequestCard extends StatelessWidget {
  const _MyRequestCard({required this.request});

  final BookingRequest request;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<MyBookingRequestsCubit>();
    return Semantics(
      container: true,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(request.courseTitle, style: textTheme.titleMedium)),
                bookingStatusChip(l10n, request.status),
              ],
            ),
            Text(request.teacherName, style: textTheme.bodyMedium?.copyWith(color: AppColors.inkMuted)),
            const SizedBox(height: AppSpacing.xs),
            for (final slot in request.slots)
              InfoLine(
                icon: slot.approved ? Icons.check_circle_outline : Icons.schedule,
                text: slotLabel(context, slot),
                color: slot.approved ? AppColors.success : null,
              ),
            InfoLine(
              icon: Icons.date_range_outlined,
              text: l10n.bookingRange(dateLabel(context, request.startDate), dateLabel(context, request.endDate)),
            ),
            InfoLine(icon: Icons.public, text: l10n.bookingTimeZoneNote(request.timeZoneId)),
            if (request.status == BookingStatus.approved)
              InfoLine(icon: Icons.event_available_outlined, text: l10n.bookingSessionCount(request.sessionCount)),
            if (request.decisionNote case final note?) ...[
              const SizedBox(height: AppSpacing.xs),
              Text('“$note”', style: textTheme.bodyLarge),
            ],
            if (request.status == BookingStatus.pending) ...[
              const SizedBox(height: AppSpacing.xs),
              InfoLine(icon: Icons.info_outline, text: l10n.bookingNothingReserved),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: AppColors.error),
                  onPressed: () async {
                    if (!await confirm(
                      context,
                      message: l10n.bookingWithdrawConfirm,
                      confirmLabel: l10n.actionWithdraw,
                    )) {
                      return;
                    }
                    final failure = await cubit.withdraw(request.id);
                    if (failure != null && context.mounted) showFailure(context, failure);
                  },
                  child: Text(l10n.actionWithdraw),
                ),
              ),
            ],
            if (_canRequestAgain(request))
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  icon: const Icon(Icons.replay_rounded),
                  onPressed: () => context.push(AppRoutes.bookLessons(request.courseId), extra: request),
                  label: Text(l10n.bookingRequestAgain),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// A declined or withdrawn request, or an approved series that has ended, can start a new one with the same times.
  static bool _canRequestAgain(BookingRequest request) =>
      request.courseId.isNotEmpty &&
      switch (request.status) {
        BookingStatus.rejected || BookingStatus.withdrawn => true,
        BookingStatus.approved => request.endDate.isBefore(DateUtils.dateOnly(DateTime.now())),
        BookingStatus.pending => false,
      };
}
