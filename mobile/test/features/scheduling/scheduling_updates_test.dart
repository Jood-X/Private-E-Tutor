import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/auth/models/auth_repository.dart';
import 'package:etutor_app/features/scheduling/controllers/scheduling_cubits.dart';
import 'package:etutor_app/features/scheduling/data/seen_decisions_store.dart';
import 'package:etutor_app/features/scheduling/models/scheduling_models.dart';
import 'package:etutor_app/features/scheduling/views/book_lessons_screen.dart';
import 'package:etutor_app/features/scheduling/views/student_schedule_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_auth_repository.dart';
import '../../helpers/fake_content_repositories.dart';
import '../../helpers/fake_scheduling_repositories.dart';
import '../../helpers/pump_screen.dart';
import '../../helpers/test_app.dart';

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// Tuesday 4:00 PM for two hours (inside the sample teacher's Tuesday hours).
BookingRequest _tuesdayRequest({required BookingStatus status, DateTime? endDate}) => BookingRequest(
  id: 'br-9',
  courseId: 'c-1',
  teacherName: 'Khaled',
  studentName: 'Lina',
  courseTitle: 'Physics 12',
  status: status,
  startDate: DateTime(2030, 1, 5),
  endDate: endDate ?? DateTime(2030, 2, 1),
  timeZoneId: 'Asia/Amman',
  mode: LessonMode.inPerson,
  requestedAt: DateTime.utc(2029, 12, 20),
  sessionCount: 0,
  slots: const [BookingSlot(id: 'slot-tue', day: 2, start: 16 * 60, durationMinutes: 120)],
);

void main() {
  group('Schedule tab badge', () {
    test('teachers see how many requests wait for an answer', () async {
      final teacher =
          FakeTeacherSchedulingRepository()
            ..requestsResult = ApiSuccess([
              sampleRequest(id: 'a'),
              sampleRequest(id: 'b'),
              sampleRequest(id: 'c', status: BookingStatus.approved),
            ]);
      final badge = ScheduleBadgeCubit.teacher(teacher);

      await badge.refresh();

      expect(badge.state, 2);
      await badge.close();
    });

    test('students see decisions made since they last opened the Schedule tab', () async {
      var now = DateTime.utc(2030, 1, 10);
      final student = FakeStudentSchedulingRepository();
      final seen = MemorySeenDecisionsStore();
      final badge = ScheduleBadgeCubit.student(repository: student, seen: seen, userId: 'u-1', now: () => now);

      // First use: an old decision is not news.
      student.requestsResult = ApiSuccess([
        sampleRequest(id: 'old', status: BookingStatus.rejected, decidedAt: DateTime.utc(2030, 1, 1)),
      ]);
      await badge.refresh();
      expect(badge.state, 0);

      student.requestsResult = ApiSuccess([
        sampleRequest(id: 'old', status: BookingStatus.rejected, decidedAt: DateTime.utc(2030, 1, 1)),
        sampleRequest(id: 'new', status: BookingStatus.approved, decidedAt: DateTime.utc(2030, 1, 11)),
      ]);
      await badge.refresh();
      expect(badge.state, 1);

      now = DateTime.utc(2030, 1, 12);
      await badge.opened();
      expect(badge.state, 0);
      await badge.refresh();
      expect(badge.state, 0, reason: 'seen when the tab was opened');
      await badge.close();
    });

    testWidgets('the badge shows on the teacher\'s Schedule tab', (tester) async {
      _phone(tester);
      final app = await TestApp.pump(tester);
      await app.session.startSession(const AuthSession(tokens: tokensA, user: teacherUser));
      await tester.pumpAndSettle();

      expect(find.byType(Badge), findsOneWidget);
      expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);
    });
  });

  test('time off can cancel the lessons it covers and reports how many', () async {
    final teacher = FakeTeacherSchedulingRepository()..lessonsInsideTimeOff = 3;
    final editor = AvailabilityEditorCubit(teacher);
    await editor.load();

    final (failure, cancelled) = await editor.addTimeOff(
      DateTime(2030, 1, 6),
      DateTime(2030, 1, 9),
      reason: 'Conference',
      cancelCoveredLessons: true,
    );

    expect(failure, isNull);
    expect(cancelled, 3);
    expect(teacher.timeOffCancelFlags, [true]);
    await editor.close();
  });

  testWidgets('a declined request can be requested again; a pending one cannot', (tester) async {
    _phone(tester);
    final student =
        FakeStudentSchedulingRepository()
          ..requestsResult = ApiSuccess([
            _tuesdayRequest(status: BookingStatus.pending),
            _tuesdayRequest(status: BookingStatus.rejected),
          ]);
    await pumpScreen(
      tester,
      StudentScheduleScreen(
        createSessions: () => StudentSessionsCubit(student),
        createRequests: () => MyBookingRequestsCubit(student),
      ),
    );
    await tester.tap(find.text('Lesson requests'));
    await tester.pumpAndSettle();

    expect(find.text('Request again'), findsOneWidget);
  });

  testWidgets('requesting again fills the form, and shows the student\'s own time when it differs', (tester) async {
    _phone(tester);
    final student = FakeStudentSchedulingRepository();
    // The first Tuesday lesson, an hour later on this device's clock than the teacher's 4:00 PM.
    final firstLocal = DateTime(2030, 1, 8, 17);
    student.firstStarts = {2: firstLocal.toUtc()};
    await pumpScreen(
      tester,
      BookLessonsScreen(
        createController:
            () => BookLessonsCubit(
              learning: FakeLearningRepository(),
              scheduling: student,
              courseId: 'c-1',
              today: DateTime(2030, 1, 4),
              previous: _tuesdayRequest(status: BookingStatus.rejected),
            ),
        onBooked: (_) {},
      ),
    );

    await tester.scrollUntilVisible(find.textContaining('a week'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Tuesday · 4:00 PM–6:00 PM'), findsOneWidget, reason: '2 hours, as before');
    expect(find.text('Your time: Tuesday · 5:00 PM–7:00 PM'), findsOneWidget);
    expect(find.text('In person'), findsOneWidget);
  });
}
