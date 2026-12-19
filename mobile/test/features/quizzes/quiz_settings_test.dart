import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/design_system/components/app_status_chip.dart';
import 'package:etutor_app/features/content/models/content_models.dart';
import 'package:etutor_app/features/learning/controllers/learning_cubits.dart';
import 'package:etutor_app/features/learning/views/student_lesson_screen.dart';
import 'package:etutor_app/features/quizzes/controllers/teacher_quiz_cubits.dart';
import 'package:etutor_app/features/quizzes/models/quiz_models.dart';
import 'package:etutor_app/features/quizzes/views/quiz_editor_screen.dart';
import 'package:etutor_app/features/quizzes/views/quiz_settings_screen.dart';
import 'package:etutor_app/features/quizzes/views/topics_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_assignment_repositories.dart';
import '../../helpers/fake_content_repositories.dart';
import '../../helpers/fake_quiz_repositories.dart';
import '../../helpers/pump_screen.dart';

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text).hitTestable();
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 100, scrollable: find.byType(Scrollable).first);
  }
  await tester.tap(target.last);
  await tester.pumpAndSettle();
}

const _notesLesson = LessonDetail(
  id: 'l-1',
  courseId: 'c-1',
  title: 'Speed',
  summary: '',
  notes: 'Speed is distance over time.',
  status: ContentStatus.published,
  resources: [],
);

const _lessons = [
  LessonOption(id: 'l-1', unitId: 'u-1', title: 'Speed', unitTitle: 'Motion'),
  LessonOption(id: 'l-2', unitId: 'u-1', title: 'Velocity', unitTitle: 'Motion'),
];

void main() {
  testWidgets('quiz settings: lesson link, scoring and the due-after-opens check', (tester) async {
    _phone(tester);
    QuizSettings? saved;
    await pumpScreen(
      tester,
      Builder(
        builder:
            (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    saved = await Navigator.of(context).push<QuizSettings>(
                      MaterialPageRoute(
                        builder:
                            (_) => QuizSettingsScreen(
                              lessons: _lessons,
                              initial: QuizSettings(
                                kind: AssessmentKind.quiz,
                                title: 'Check',
                                availableFrom: DateTime.utc(2030, 1, 10, 8),
                                dueAt: DateTime.utc(2030, 1, 5, 8),
                              ),
                            ),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await _tap(tester, 'Latest attempt');
    await tester.scrollUntilVisible(
      find.byType(DropdownButtonFormField<String?>),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byType(DropdownButtonFormField<String?>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Motion · Velocity').last);
    await tester.pumpAndSettle();

    await _tap(tester, 'Save');
    expect(saved, isNull, reason: 'the due date is before the opening date');
    expect(find.text('The due date must be after the opening date.'), findsOneWidget);

    // Clear the due date and save.
    final clear = find.byTooltip('Clear');
    await tester.tap(clear.last);
    await tester.pumpAndSettle();
    await _tap(tester, 'Save');

    expect(saved?.lessonId, 'l-2');
    expect(saved?.unitId, 'u-1');
    expect(saved?.attemptScoring, AttemptScoring.latest);
    expect(saved?.dueAt, isNull);
    expect(saved?.availableFrom?.toUtc(), DateTime.utc(2030, 1, 10, 8));
    final json = saved!.toJson();
    expect(
      (json['lessonId'], json['attemptScoring'], json['availableFromUtc']),
      ('l-2', 'Latest', '2030-01-10T08:00:00.000Z'),
    );
  });

  testWidgets('question points and order are changed from the question menu', (tester) async {
    _phone(tester);
    final teacher = FakeTeacherQuizRepository()..quiz = quizDetail(questions: [bankQuestion('b1'), bankQuestion('b2')]);
    await pumpScreen(
      tester,
      QuizEditorScreen(
        createController: () => QuizEditorCubit(repository: teacher, quizId: 'quiz-1'),
        createBankController: (courseId) => BankPickerCubit(repository: teacher, courseId: courseId),
        createResultsController: () => QuizResultsCubit(repository: teacher, quizId: 'quiz-1'),
      ),
    );

    Finder menuOf(String id) => find.descendant(
      of: find.ancestor(of: find.textContaining('Bank question $id'), matching: find.byType(AppCard)).first,
      matching: find.byTooltip('Show menu'),
    );
    await tester.tap(menuOf('b1'));
    await tester.pumpAndSettle();
    expect(find.text('Move up'), findsNothing, reason: 'already first');
    await _tap(tester, 'Change points');
    await tester.enterText(find.byType(TextField).last, '2.5');
    await _tap(tester, 'Save');
    expect(teacher.setCalls.last.map((item) => (item.questionId, item.points)), [('b1', 2.5), ('b2', 1.0)]);

    await tester.tap(menuOf('b2'));
    await tester.pumpAndSettle();
    await _tap(tester, 'Move up');
    expect(teacher.setCalls.last.map((item) => item.questionId), ['b2', 'b1']);
  });

  testWidgets('topics are renamed and deleted', (tester) async {
    _phone(tester);
    final teacher = FakeTeacherQuizRepository()..topicList = const [Topic(id: 't-1', name: 'Forces', questionCount: 3)];
    await pumpScreen(tester, TopicsScreen(createController: () => TopicsCubit(repository: teacher, courseId: 'c-1')));
    expect(find.text('3 questions'), findsOneWidget);

    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await _tap(tester, 'Rename');
    await tester.enterText(find.byType(TextField).last, "Newton's laws");
    await _tap(tester, 'Save');
    expect(find.text("Newton's laws"), findsOneWidget);

    await tester.tap(find.byTooltip('Show menu'));
    await tester.pumpAndSettle();
    await _tap(tester, 'Delete');
    await _tap(tester, 'Delete');
    expect(teacher.deletedTopics, ['t-1']);
    expect(find.text('No topics yet.'), findsOneWidget);
  });

  testWidgets("a lesson lists its quizzes; there is no 'mark done' while one is to do", (tester) async {
    _phone(tester);
    final learning =
        FakeLearningRepository()
          ..lessonResult = const ApiSuccess(_notesLesson)
          ..progress = const LessonProgress(
            lessonId: 'l-1',
            status: LessonProgressStatus.inProgress,
            resources: [],
            quizzes: [
              LessonQuiz(id: 'quiz-1', title: 'Lesson check', isExam: false, isDone: false, passingPercent: 50),
            ],
          );
    await pumpScreen(
      tester,
      StudentLessonScreen(
        createController: () => StudentLessonCubit(repository: learning, lessonId: 'l-1'),
        createProgressController: () => LessonProgressCubit(repository: learning, lessonId: 'l-1'),
        openLink: (_) async => true,
        files: FakeFileGateway(),
      ),
    );

    await tester.scrollUntilVisible(find.text('Lesson check'), 100, scrollable: find.byType(Scrollable).first);
    expect(find.text('Pass mark 50%'), findsOneWidget);
    expect(find.text('To do'), findsOneWidget);
    expect(find.text('Mark lesson as done'), findsNothing);
  });
}
