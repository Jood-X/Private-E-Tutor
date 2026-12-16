import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/scheduling/controllers/scheduling_cubits.dart';
import 'package:etutor_app/features/scheduling/models/scheduling_models.dart';
import 'package:etutor_app/features/scheduling/views/book_lessons_screen.dart';
import 'package:etutor_app/features/scheduling/views/scheduling_widgets.dart';
import 'package:etutor_app/features/scheduling/views/student_schedule_screen.dart';
import 'package:etutor_app/features/scheduling/views/teacher_schedule_screen.dart';
import 'package:etutor_app/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_content_repositories.dart';
import '../../helpers/fake_scheduling_repositories.dart';
import '../../helpers/pump_screen.dart';

void main() {
  group('parsing', () {
    test('availability, requests and sessions as the server sends them', () {
      final availability = PublicAvailability.fromJson({
        'teacherId': 't-1',
        'teacherName': 'Khaled',
        'timeZoneId': 'Asia/Amman',
        'isAcceptingStudents': true,
        'windows': [
          {'day': 'Sunday', 'start': '16:00:00', 'end': '20:00:00'},
        ],
        'booked': [
          {'day': 'Tuesday', 'start': '18:30:00', 'end': '20:30:00'},
        ],
      });
      expect(availability.windows.single, const WeeklyWindow(day: 0, start: 960, end: 1200));
      expect(availability.booked.single, const WeeklyWindow(day: 2, start: 1110, end: 1230));

      final session = LessonSession.fromJson({
        'id': 's-1',
        'recurringBookingId': 'rb-1',
        'teacherId': 't-1',
        'teacherName': 'Khaled',
        'studentId': 'u-1',
        'studentName': 'Lina',
        'courseTitle': 'Physics 12',
        'startUtc': '2030-01-06T14:00:00', // read back from the database: no "Z"
        'endUtc': '2030-01-06T15:00:00Z',
        'originalStartUtc': '2030-01-06T14:00:00',
        'status': 'Rescheduled',
        'mode': 'InPerson',
        'meetingUrl': null,
        'location': 'Library',
        'teacherTimeZoneId': 'Asia/Amman',
        'changeReason': 'Traffic',
        'canCancel': true,
        'canReschedule': false,
      });
      expect(session.start, DateTime.utc(2030, 1, 6, 14));
      expect(session.length, const Duration(hours: 1));
      expect((session.status, session.mode), (SessionStatus.rescheduled, LessonMode.inPerson));
    });

    test('a new request uses the API names for days and modes', () {
      final json =
          NewBooking(
            courseId: 'c-1',
            startDate: DateTime(2030, 1, 5),
            endDate: DateTime(2030, 2, 1),
            mode: LessonMode.inPerson,
            slots: const [SlotChoice(day: 0, start: 17 * 60, durationMinutes: 60)],
          ).toJson();
      expect(json['startDate'], '2030-01-05');
      expect(json['mode'], 'InPerson');
      expect(json['slots'], [
        {'day': 'Sunday', 'start': '17:00:00', 'durationMinutes': 60},
      ]);
    });
  });

  testWidgets('dates use Western digits in Arabic too (decision D15)', (tester) async {
    late String date;
    late String day;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) {
            date = dateLabel(context, DateTime(2030, 1, 5));
            day = dayHeading(context, DateTime(2030, 1, 6));
            return const SizedBox();
          },
        ),
      ),
    );
    expect(date, contains('2030'));
    expect(day, contains('6'));
    expect(RegExp('[٠-٩]').hasMatch(date + day), isFalse);
  });

  group('booking rules', () {
    const windows = [
      WeeklyWindow(day: 0, start: 16 * 60, end: 20 * 60),
      WeeklyWindow(day: 2, start: 16 * 60, end: 18 * 60),
    ];

    test('offers every half hour where the whole lesson fits', () {
      expect(BookingRules.startOptions(windows, 0, 60), [960, 990, 1020, 1050, 1080, 1110, 1140]);
      expect(BookingRules.startOptions(windows, 0, 120), [960, 990, 1020, 1050, 1080]);
      expect(BookingRules.startOptions(windows, 2, 120), [960]);
      expect(BookingRules.startOptions(windows, 1, 60), isEmpty);
      expect(BookingRules.openDays(windows, 120), {0, 2});
    });

    test('marks times that overlap a confirmed weekly lesson', () {
      const booked = [WeeklyWindow(day: 0, start: 17 * 60, end: 18 * 60)];
      expect(BookingRules.isBooked(booked, 0, 16 * 60, 120), isTrue);
      expect(BookingRules.isBooked(booked, 0, 16 * 60, 60), isFalse);
      expect(BookingRules.isBooked(booked, 2, 17 * 60, 60), isFalse);
    });

    test('counts the lessons in the period', () {
      // Saturday 5 January to Friday 1 February 2030: four Sundays and four Tuesdays.
      expect(BookingRules.lessonCount(DateTime(2030, 1, 5), DateTime(2030, 2, 1), [0, 2]), 8);
      expect(BookingRules.endDate(DateTime(2030, 1, 5), 4), DateTime(2030, 2, 1));
    });
  });

  group('booking form', () {
    BookLessonsCubit cubit(FakeStudentSchedulingRepository scheduling) => BookLessonsCubit(
      learning: FakeLearningRepository(),
      scheduling: scheduling,
      courseId: 'c-1',
      today: DateTime(2030, 1, 4),
    );

    test('a longer lesson drops a time that no longer fits or is taken', () async {
      final scheduling = FakeStudentSchedulingRepository();
      final form = cubit(scheduling);
      await form.load();
      expect(form.state.context.value?.course.teacherId, 't-1');
      expect(form.state.startDate, DateTime(2030, 1, 5));

      form
        ..toggleDay(0)
        ..pickStart(0, 16 * 60);
      expect(form.state.canSubmit, isTrue);

      form.setDuration(120); // 16:00–18:00 would overlap the booked 17:00–18:00
      expect(form.state.startByDay, {0: null});
      expect(form.state.canSubmit, isFalse);

      form.pickStart(0, 18 * 60);
      final result = await form.submit(note: '  Exam prep ');
      expect(result, isA<ApiSuccess<BookingRequest>>());
      final sent = scheduling.requested.single;
      expect(sent.slots, const [SlotChoice(day: 0, start: 18 * 60, durationMinutes: 120)]);
      expect((sent.startDate, sent.endDate, sent.note), (DateTime(2030, 1, 5), DateTime(2030, 3, 1), 'Exam prep'));
      await form.close();
    });

    testWidgets('unavailable days and taken times are labelled; the summary says nothing is reserved', (tester) async {
      final scheduling = FakeStudentSchedulingRepository();
      var booked = false;
      await pumpScreen(
        tester,
        BookLessonsScreen(
          createController:
              () => BookLessonsCubit(learning: FakeLearningRepository(), scheduling: scheduling, courseId: 'c-1'),
          onBooked: (_) => booked = true,
        ),
      );

      expect(find.text("Times are in the teacher's time zone (Asia/Amman)."), findsOneWidget);
      expect(find.text('Not available'), findsNWidgets(5)); // only Sunday and Tuesday are open
      expect(find.bySemanticsLabel('Mon, Not available'), findsOneWidget);

      await tester.tap(find.text('Sun'));
      await tester.pumpAndSettle();
      expect(find.text('Start time on Sunday'), findsOneWidget);
      expect(find.bySemanticsLabel('5:00 PM, Booked'), findsOneWidget);

      await tester.ensureVisible(find.text('4:00 PM'));
      await tester.tap(find.text('4:00 PM'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('1 lesson a week'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Nothing is reserved until the teacher approves.'), findsOneWidget);
      expect(find.text('8 lessons in total'), findsOneWidget);

      await tester.tap(find.text('Send request'));
      await tester.pumpAndSettle();
      expect(scheduling.requested.single.slots.single, const SlotChoice(day: 0, start: 16 * 60, durationMinutes: 60));
      expect(booked, isTrue);
    });
  });

  group('schedules', () {
    testWidgets('the student sees the lesson with a join link and can cancel it', (tester) async {
      final scheduling = FakeStudentSchedulingRepository()..sessionsResult = ApiSuccess([sampleSession]);
      await pumpScreen(
        tester,
        StudentScheduleScreen(
          createSessions: () => StudentSessionsCubit(scheduling),
          createRequests: () => MyBookingRequestsCubit(scheduling),
        ),
      );

      expect(find.text('Physics 12'), findsOneWidget);
      expect(find.text('Join'), findsOneWidget);
      expect(find.text('You can cancel a lesson up to 24 hours before it starts.'), findsOneWidget);

      await tester.tap(find.text('Cancel lesson'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Exam');
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel lesson'));
      await tester.pumpAndSettle();
      expect(scheduling.cancelled.single, ('s-1', 'Exam'));
    });

    testWidgets('the teacher sees clashes and approves only the free lesson with a meeting link', (tester) async {
      final scheduling = FakeTeacherSchedulingRepository();
      await pumpScreen(
        tester,
        TeacherScheduleScreen(
          createSessions: () => TeacherSessionsCubit(scheduling),
          createInbox: () => BookingInboxCubit(scheduling),
          onOpenAvailability: (_) {},
        ),
      );

      expect(find.text('Lina'), findsOneWidget);
      expect(find.textContaining('clashes with another lesson'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
      await tester.pumpAndSettle();
      expect(find.text('Approve 1 lesson a week'), findsOneWidget); // the clashing Sunday starts unticked

      await tester.enterText(find.byType(TextField), 'http://meet.example.com');
      await tester.tap(find.text('Approve 1 lesson a week'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a link that starts with https://'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'https://meet.example.com/abc');
      await tester.tap(find.text('Approve 1 lesson a week'));
      await tester.pumpAndSettle();
      final (requestId, slotIds, meetingUrl, location) = scheduling.approvals.single;
      expect((requestId, meetingUrl, location), ('br-1', 'https://meet.example.com/abc', null));
      expect(slotIds, ['slot-tue']);
    });
  });

  group('availability editor', () {
    test('rejects overlapping hours and saves the whole week', () async {
      final scheduling = FakeTeacherSchedulingRepository();
      final editor = AvailabilityEditorCubit(scheduling);
      await editor.load();
      expect(editor.addWindow(const WeeklyWindow(day: 0, start: 19 * 60, end: 21 * 60)), isFalse);
      expect(editor.addWindow(const WeeklyWindow(day: 3, start: 18 * 60, end: 17 * 60)), isFalse);
      expect(editor.addWindow(const WeeklyWindow(day: 3, start: 9 * 60, end: 12 * 60)), isTrue);
      expect(editor.state.dirty, isTrue);

      expect(await editor.save(), isNull);
      expect(scheduling.savedWindows.single, const [
        WeeklyWindow(day: 0, start: 16 * 60, end: 20 * 60),
        WeeklyWindow(day: 3, start: 9 * 60, end: 12 * 60),
      ]);
      expect(editor.state.dirty, isFalse);
      await editor.close();
    });
  });
}
