import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/scheduling_models.dart';

String _locale(BuildContext context) => Localizations.localeOf(context).toLanguageTag();

/// Western digits in every language (decision D15), as for times.
DateFormat _western(DateFormat format) => format..useNativeDigits = false;

/// 1 January 2023 was a Sunday, so day N (0 = Sunday) is 1 + N January.
DateTime _referenceDate(int day) => DateTime(2023, 1, 1 + day);

String dayName(BuildContext context, int day) =>
    _western(DateFormat.EEEE(_locale(context))).format(_referenceDate(day));

String shortDayName(BuildContext context, int day) =>
    _western(DateFormat.E(_locale(context))).format(_referenceDate(day));

/// Days in the order of the user's locale (Saturday, Sunday or Monday first).
List<int> orderedDays(BuildContext context) {
  final first = MaterialLocalizations.of(context).firstDayOfWeekIndex; // 0 = Sunday
  return [for (var offset = 0; offset < 7; offset++) (first + offset) % 7];
}

String timeLabel(BuildContext context, int minutes) => MaterialLocalizations.of(context).formatTimeOfDay(
  TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
  alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
);

String timeRangeLabel(BuildContext context, int start, int end) =>
    '${timeLabel(context, start)}–${timeLabel(context, end % (24 * 60))}';

String clockLabel(BuildContext context, DateTime local) => timeLabel(context, local.hour * 60 + local.minute);

String dateLabel(BuildContext context, DateTime date) => _western(DateFormat.yMMMd(_locale(context))).format(date);

/// "Sunday, 21 Dec" style heading for a day of lessons.
String dayHeading(BuildContext context, DateTime local) =>
    _western(DateFormat.MMMMEEEEd(_locale(context))).format(local);

String durationLabel(AppLocalizations l10n, int minutes) => minutes >= 120 ? l10n.duration2h : l10n.duration1h;

String modeLabel(AppLocalizations l10n, LessonMode mode) => switch (mode) {
  LessonMode.online => l10n.modeOnline,
  LessonMode.inPerson => l10n.modeInPerson,
};

/// "Sunday 17:00 · 1 hour".
String slotLabel(BuildContext context, BookingSlot slot) {
  final l10n = AppLocalizations.of(context);
  return '${dayName(context, slot.day)} ${timeLabel(context, slot.start)} · ${durationLabel(l10n, slot.durationMinutes)}';
}

AppStatusChip bookingStatusChip(AppLocalizations l10n, BookingStatus status) => switch (status) {
  BookingStatus.pending => AppStatusChip(label: l10n.bookingPending, tone: StatusTone.warning),
  BookingStatus.approved => AppStatusChip(label: l10n.bookingApproved, tone: StatusTone.success),
  BookingStatus.rejected => AppStatusChip(label: l10n.bookingRejected, tone: StatusTone.danger),
  BookingStatus.withdrawn => AppStatusChip(label: l10n.bookingWithdrawn),
};

AppStatusChip? sessionStatusChip(AppLocalizations l10n, SessionStatus status) => switch (status) {
  SessionStatus.scheduled => null,
  SessionStatus.rescheduled => AppStatusChip(label: l10n.sessionRescheduled, tone: StatusTone.info),
  SessionStatus.cancelled => AppStatusChip(label: l10n.sessionCancelled, tone: StatusTone.danger),
};

/// Card actions sit side by side, so they must not take the theme's full-width button size.
const _compactSize = Size(88, AppSizes.minTouchTarget);
final compactFilledStyle = FilledButton.styleFrom(minimumSize: _compactSize);
final compactOutlinedStyle = OutlinedButton.styleFrom(minimumSize: _compactSize);
final compactTextStyle = TextButton.styleFrom(minimumSize: _compactSize, foregroundColor: AppColors.error);

/// Groups sessions by their local calendar day, in order.
List<(DateTime, List<LessonSession>)> groupByDay(List<LessonSession> sessions) {
  final groups = <DateTime, List<LessonSession>>{};
  for (final session in [...sessions]..sort((a, b) => a.start.compareTo(b.start))) {
    final local = session.start.toLocal();
    groups.putIfAbsent(DateTime(local.year, local.month, local.day), () => []).add(session);
  }
  return [for (final MapEntry(:key, :value) in groups.entries) (key, value)];
}

/// One lesson: time (device time), course, the other person, place or link, status and actions.
class SessionCard extends StatelessWidget {
  const SessionCard({required this.session, required this.otherPerson, this.actions = const [], super.key});

  final LessonSession session;
  final String otherPerson;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final start = session.start.toLocal();
    final end = session.end.toLocal();
    final cancelled = session.status == SessionStatus.cancelled;
    final chip = sessionStatusChip(l10n, session.status);
    final time = '${clockLabel(context, start)}–${clockLabel(context, end)}';
    final where = switch (session.mode) {
      LessonMode.online => l10n.modeOnline,
      LessonMode.inPerson => session.location ?? l10n.modeInPerson,
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            container: true,
            excludeSemantics: true,
            label: [
              time,
              session.courseTitle,
              otherPerson,
              where,
              if (chip != null) chip.label,
              if (session.changeReason case final reason?) reason,
            ].join(', '),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        time,
                        style: textTheme.titleMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                          decoration: cancelled ? TextDecoration.lineThrough : null,
                        ),
                      ),
                    ),
                    if (chip != null) chip,
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(session.courseTitle, style: textTheme.bodyLarge),
                Text(otherPerson, style: textTheme.bodyMedium?.copyWith(color: AppColors.inkMuted)),
                const SizedBox(height: AppSpacing.xxs),
                Row(
                  children: [
                    Icon(
                      session.mode == LessonMode.online ? Icons.videocam_outlined : Icons.place_outlined,
                      size: 18,
                      color: AppColors.inkMuted,
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    Expanded(child: Text(where, style: textTheme.bodyMedium?.copyWith(color: AppColors.inkMuted))),
                  ],
                ),
                if (session.changeReason case final reason?) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text('“$reason”', style: textTheme.bodySmall),
                ],
              ],
            ),
          ),
          if (actions.isNotEmpty && !cancelled) ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}

/// A list of sessions with a heading per day.
class SessionDayList extends StatelessWidget {
  const SessionDayList({required this.sessions, required this.cardFor, super.key});

  final List<LessonSession> sessions;
  final Widget Function(LessonSession session) cardFor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (day, items) in groupByDay(sessions)) ...[
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
            child: Semantics(header: true, child: Text(dayHeading(context, day), style: textTheme.titleSmall)),
          ),
          for (final session in items) ...[cardFor(session), const SizedBox(height: AppSpacing.sm)],
        ],
      ],
    );
  }
}

/// A selectable time or day. Unavailable ones are drawn with a dashed border and a visible label
/// (design-direction.md: "shown dashed and labelled, not just greyed out").
class SlotChip extends StatelessWidget {
  const SlotChip({required this.label, required this.selected, this.onPressed, this.unavailableLabel, super.key});

  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  /// When set, the chip is unavailable and shows this text under its label.
  final String? unavailableLabel;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final unavailable = unavailableLabel != null;
    final foreground = selected ? AppColors.onPrimary : (unavailable ? AppColors.inkMuted : AppColors.ink);
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSizes.minTouchTarget, minWidth: 72),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: textTheme.labelLarge?.copyWith(
                color: foreground,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (unavailableLabel case final text?) Text(text, style: textTheme.labelSmall?.copyWith(color: foreground)),
          ],
        ),
      ),
    );
    return Semantics(
      button: !unavailable,
      selected: selected,
      enabled: !unavailable,
      label: unavailable ? '$label, $unavailableLabel' : label,
      excludeSemantics: true,
      child:
          unavailable
              ? CustomPaint(painter: const _DashedBorderPainter(), child: content)
              : Material(
                color: selected ? AppColors.primary : AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: const BorderRadius.all(AppRadii.chip),
                  side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(onTap: onPressed, child: content),
              ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint =
        Paint()
          ..color = AppColors.inputBorder
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, AppRadii.chip));
    for (final metric in path.computeMetrics()) {
      for (var distance = 0.0; distance < metric.length; distance += 8) {
        canvas.drawPath(metric.extractPath(distance, distance + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A small icon + text line used in summaries and request cards.
class InfoLine extends StatelessWidget {
  const InfoLine({required this.icon, required this.text, this.color, super.key});

  final IconData icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(color: color ?? AppColors.inkMuted);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: Icon(icon, size: 18, color: color ?? AppColors.inkMuted)),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }
}
