import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/content/models/content_models.dart';
import 'package:etutor_app/features/learning/controllers/learning_cubits.dart';
import 'package:etutor_app/features/learning/models/learning_models.dart';
import 'package:etutor_app/features/learning/views/my_learning_screen.dart';
import 'package:etutor_app/features/learning/views/student_lesson_screen.dart';
import 'package:etutor_app/features/learning/views/youtube_embed.dart';
import 'package:etutor_app/features/teaching/controllers/enrollment_requests_cubit.dart';
import 'package:etutor_app/features/teaching/models/teaching_models.dart';
import 'package:etutor_app/features/teaching/views/enrollment_requests_screen.dart';
import 'package:etutor_app/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_assignment_repositories.dart';
import '../../helpers/fake_catalog_repository.dart';
import '../../helpers/fake_content_repositories.dart';
import '../../helpers/pump_screen.dart';

Future<void> pumpLesson(WidgetTester tester, FakeLearningRepository learning) => pumpScreen(
  tester,
  StudentLessonScreen(
    createController: () => StudentLessonCubit(repository: learning, lessonId: 'l-1'),
    createProgressController: () => LessonProgressCubit(repository: learning, lessonId: 'l-1'),
    openLink: (_) async => true,
    files: FakeFileGateway(),
  ),
);

void main() {
  group('parsing', () {
    test('lesson progress, outline status and teacher activity', () {
      final progress = LessonProgress.fromJson({
        'lessonId': 'l-1',
        'status': 'Completed',
        'completedAtUtc': '2026-11-30T10:00:00',
        'resources': [
          {'resourceId': 'r-1', 'coveragePercent': 92.5, 'positionSeconds': 300, 'isCompleted': true},
        ],
      });
      expect(progress.isCompleted, isTrue);
      expect(progress.forResource('r-1')?.coveragePercent, 92.5);
      expect(progress.forResource('missing'), isNull);
      expect(LessonProgressStatus.fromName(null), isNull);
    });

    test('lesson counts use the right plural forms in both languages', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final ar = lookupAppLocalizations(const Locale('ar'));

      expect(en.lessonsProgress(0, 1), '0 of 1 lesson');
      expect(en.lessonsProgress(2, 4), '2 of 4 lessons');
      expect(ar.lessonsProgress(0, 2), '0 من درسين');
      expect(ar.lessonsProgress(3, 5), '3 من 5 دروس');
    });

    test('the embed sample is read whether or not Android double-encodes it', () {
      expect(YouTubeEmbed.parseSample('[12.5, 600, true]'), (currentTime: 12.5, duration: 600.0, playing: true));
      expect(YouTubeEmbed.parseSample('"[3, null, false]"'), (currentTime: 3.0, duration: null, playing: false));
      expect(YouTubeEmbed.parseSample(''), isNull);
      expect(YouTubeEmbed.parseSample('"not json'), isNull);
    });
  });

  group('video reports', () {
    test('a report updates what the player shows as watched', () async {
      final learning =
          FakeLearningRepository()
            ..progress = const LessonProgress(
              lessonId: 'l-1',
              status: LessonProgressStatus.inProgress,
              resources: [
                ResourceProgress(resourceId: 'r-3', coveragePercent: 45, positionSeconds: 270, isCompleted: false),
              ],
            );
      final cubit = VideoPlaybackCubit(repository: learning, resourceId: 'r-3');

      final sent = await cubit.report(
        segments: const [WatchedSegment(0, 270)],
        positionSeconds: 270,
        durationSeconds: 600,
      );

      expect(sent, isTrue);
      expect(learning.videoReports.single, ('r-3', const [WatchedSegment(0, 270)], 270, 600));
      expect(cubit.watched.value?.coveragePercent, 45);
      await cubit.close();
    });

    test('a failed report says so, so the player keeps the segments', () async {
      final learning = FakeLearningRepository()..progressError = const ApiError(networkFailure);
      final cubit = VideoPlaybackCubit(repository: learning, resourceId: 'r-3');

      expect(await cubit.report(segments: const [WatchedSegment(0, 10)], positionSeconds: 10), isFalse);
      await cubit.close();
    });
  });

  group('lesson screen', () {
    testWidgets('opening records the visit; marking a link done shows Done and completes the lesson', (tester) async {
      final learning = FakeLearningRepository();
      await pumpLesson(tester, learning);

      expect(learning.openedLessons, ['l-1']);
      expect(find.text('In progress'), findsOneWidget);
      expect(find.text('Mark as done'), findsNWidgets(2)); // link and document

      learning.progress = const LessonProgress(
        lessonId: 'l-1',
        status: LessonProgressStatus.completed,
        resources: [ResourceProgress(resourceId: 'r-1', coveragePercent: 0, positionSeconds: 0, isCompleted: true)],
      );
      await tester.tap(find.text('Mark as done').first);
      await tester.pumpAndSettle();

      expect(learning.completedResources, ['r-1']);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('Lesson completed. Well done!'), findsOneWidget); // confirmation
    });

    testWidgets('a notes-only lesson is completed with its own button', (tester) async {
      final learning =
          FakeLearningRepository()
            ..lessonResult = const ApiSuccess(
              LessonDetail(
                id: 'l-1',
                courseId: 'c-1',
                title: 'Reading',
                summary: '',
                notes: 'Read chapter 3.',
                status: ContentStatus.published,
                resources: [],
              ),
            );
      await pumpLesson(tester, learning);

      learning.progress = const LessonProgress(lessonId: 'l-1', status: LessonProgressStatus.completed, resources: []);
      await tester.tap(find.text('Mark lesson as done'));
      await tester.pumpAndSettle();

      expect(learning.completedLessons, ['l-1']);
      expect(find.text('Mark lesson as done'), findsNothing);
      expect(find.text('Lesson completed. Well done!'), findsWidgets); // banner (+ confirmation)
    });

    testWidgets('video tiles show how much was watched', (tester) async {
      final learning =
          FakeLearningRepository()
            ..lessonResult = const ApiSuccess(lessonWithVideo)
            ..progress = const LessonProgress(
              lessonId: 'l-1',
              status: LessonProgressStatus.inProgress,
              resources: [
                ResourceProgress(resourceId: 'r-3', coveragePercent: 45.6, positionSeconds: 300, isCompleted: false),
              ],
            );
      await pumpLesson(tester, learning);

      expect(find.text('45% watched'), findsOneWidget);
    });
  });

  testWidgets('My learning shows lesson progress for approved courses only', (tester) async {
    final learning =
        FakeLearningRepository()
          ..enrollmentsResult = const ApiSuccess([
            MyEnrollment(
              id: 'e-1',
              courseId: 'c-1',
              courseTitle: 'Physics 12',
              subjectName: 'Physics',
              teacherName: 'Khaled',
              status: EnrollmentStatus.approved,
              completedLessons: 3,
              totalLessons: 5,
            ),
            MyEnrollment(
              id: 'e-2',
              courseId: 'c-2',
              courseTitle: 'Chemistry 12',
              subjectName: 'Chemistry',
              teacherName: 'Sara',
              status: EnrollmentStatus.pending,
              totalLessons: 4,
            ),
          ]);
    await pumpScreen(tester, MyLearningScreen(createController: () => MyLearningCubit(learning)));

    expect(find.text('3 of 5 lessons'), findsOneWidget);
    expect(find.text('0 of 4 lessons'), findsNothing);
  });

  testWidgets("the teacher's student list shows progress and last activity", (tester) async {
    final teaching =
        FakeTeachingRepository()
          ..enrollmentPages[EnrollmentStatus.approved] = [
            [
              TeacherEnrollment(
                id: 'e-1',
                courseTitle: 'Physics 12',
                studentName: 'Lina',
                studentGradeName: 'Grade 12',
                status: EnrollmentStatus.approved,
                completedLessons: 2,
                totalLessons: 4,
                lastActivityAt: DateTime.utc(2026, 11, 30, 9),
              ),
              const TeacherEnrollment(
                id: 'e-2',
                courseTitle: 'Physics 12',
                studentName: 'Omar',
                studentGradeName: 'Grade 12',
                status: EnrollmentStatus.approved,
                totalLessons: 4,
              ),
            ],
          ];
    await pumpScreen(
      tester,
      EnrollmentRequestsScreen(createController: (status) => EnrollmentListCubit(repository: teaching, status: status)),
    );
    await tester.tap(find.text('Students'));
    await tester.pumpAndSettle();

    expect(find.text('2 of 4 lessons'), findsOneWidget);
    expect(find.text('Last active Nov 30'), findsOneWidget);
    expect(find.text('Not started yet'), findsOneWidget);
  });
}
