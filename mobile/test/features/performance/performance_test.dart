import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/performance/controllers/performance_cubits.dart';
import 'package:etutor_app/features/performance/models/performance_models.dart';
import 'package:etutor_app/features/performance/views/performance_screens.dart';
import 'package:etutor_app/features/performance/views/performance_widgets.dart';
import 'package:etutor_app/features/quizzes/models/quiz_models.dart';
import 'package:etutor_app/features/quizzes/views/question_form_screen.dart';
import 'package:etutor_app/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_catalog_repository.dart' show networkFailure;
import '../../helpers/fake_performance_repositories.dart';
import '../../helpers/fake_quiz_repositories.dart';
import '../../helpers/pump_screen.dart';

void main() {
  group('parsing and labels', () {
    test('a course result as the server sends it', () {
      final performance = CoursePerformance.fromJson({
        'questionCount': 7,
        'percent': 62.5,
        'level': 'Developing',
        'groups': [
          {
            'kind': 'Topic',
            'id': 't1',
            'name': 'Energy',
            'questionCount': 3,
            'correctCount': 1,
            'pointsAwarded': 1,
            'pointsPossible': 4,
            'percent': 25,
            'level': 'NeedsWork',
          },
          {
            'kind': 'Untagged',
            'id': null,
            'name': null,
            'questionCount': 1,
            'correctCount': 0,
            'pointsAwarded': 0,
            'pointsPossible': 1,
            'percent': 0,
            'level': 'NotEnoughData',
          },
        ],
      });
      expect(performance.percent, 62.5);
      expect(performance.groups.first.level, PerformanceLevel.needsWork);
      expect(performance.groups.last.kind, PerformanceGroupKind.untagged);

      final empty = CoursePerformance.fromJson({
        'questionCount': 0,
        'percent': null,
        'level': 'NotEnoughData',
        'groups': [],
      });
      expect((empty.isEmpty, empty.percent), (true, null));
    });

    test('group names and percentages read well in both languages', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final ar = lookupAppLocalizations(const Locale('ar'));
      expect(groupLabel(en, PerformanceGroupKind.topic, 'Forces'), 'Forces');
      expect(groupLabel(en, PerformanceGroupKind.unit, 'Motion'), 'Unit: Motion');
      expect(groupLabel(ar, PerformanceGroupKind.lesson, 'الاحتكاك'), 'الدرس: الاحتكاك');
      expect(groupLabel(en, PerformanceGroupKind.untagged, null), 'Questions without a topic');
      // A unit or lesson that no longer exists reads like untagged questions rather than a blank row.
      expect(groupLabel(en, PerformanceGroupKind.unit, null), 'Questions without a topic');
      expect(percentLabel(en, 62.5), '63%');
      expect(en.performanceBasedOn(1), 'Based on 1 question');
      expect(ar.classGroupStudents(2), 'طالبان');
    });
  });

  group('student', () {
    testWidgets('results are listed weakest first, with the level written out', (tester) async {
      final repository = FakePerformanceRepository();
      await pumpScreen(
        tester,
        MyPerformanceScreen(createController: () => MyPerformanceCubit(repository: repository, courseId: 'course-1')),
      );

      expect(repository.requested, ['course-1']);
      expect(find.text('Performance by topic'), findsOneWidget);
      expect(find.text('63%'), findsOneWidget);
      expect(find.text('Based on 11 questions'), findsOneWidget);

      final energy = tester.getTopLeft(find.text('Energy'));
      final forces = tester.getTopLeft(find.text('Forces'));
      expect(energy.dy, lessThan(forces.dy));
      expect(find.text('Needs work'), findsOneWidget);
      expect(find.text('1 of 4 right'), findsOneWidget);

      // Each row is one sentence for screen readers.
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel('Energy, 25%, Needs work, 1 of 4 right'), findsOneWidget);
      semantics.dispose();

      await tester.scrollUntilVisible(find.text('Unit: Motion'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Too early to tell'), findsOneWidget);
    });

    testWidgets('before any quiz the screen says what to do; a failed load can be retried', (tester) async {
      final repository =
          FakePerformanceRepository()
            ..result = const ApiSuccess(
              CoursePerformance(questionCount: 0, level: PerformanceLevel.notEnoughData, groups: []),
            );
      await pumpScreen(
        tester,
        MyPerformanceScreen(createController: () => MyPerformanceCubit(repository: repository, courseId: 'course-1')),
      );
      expect(find.text("No results yet. Finish a quiz to see how you're doing in each topic."), findsOneWidget);

      repository.result = const ApiError(networkFailure);
      await tester.pumpWidget(const SizedBox());
      await pumpScreen(
        tester,
        MyPerformanceScreen(createController: () => MyPerformanceCubit(repository: repository, courseId: 'course-1')),
      );
      expect(find.text('Try again'), findsOneWidget);

      repository.result = const ApiSuccess(samplePerformance);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Energy'), findsOneWidget);
    });
  });

  group('teacher', () {
    testWidgets('the class view shows topics and students, and opens a student', (tester) async {
      final repository = FakeTeacherPerformanceRepository();
      final opened = <String>[];
      await pumpScreen(
        tester,
        ClassPerformanceScreen(
          createController: () => ClassPerformanceCubit(repository: repository, courseId: 'course-1'),
          onOpenStudent: (_, student) => opened.add(student.studentId),
        ),
      );

      expect(find.text('Class performance'), findsOneWidget);
      expect(find.text('1 of 2 students have results'), findsOneWidget);
      expect(find.text('1 student · 1 needs work'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Omar Haddad'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Weakest: Energy'), findsOneWidget);
      expect(find.text('No results yet'), findsOneWidget);

      await tester.tap(find.text('Lina Saleh'));
      expect(opened, ['student-lina']);
    });

    testWidgets("a student's page shows their results under their name", (tester) async {
      final repository = FakeTeacherPerformanceRepository();
      await pumpScreen(
        tester,
        StudentPerformanceScreen(
          createController:
              () => StudentPerformanceCubit(repository: repository, courseId: 'course-1', studentId: 'student-lina'),
        ),
      );

      expect(repository.studentsRequested, ['student-lina']);
      expect(find.widgetWithText(AppBar, 'Lina Saleh'), findsOneWidget);
      expect(find.text('Energy'), findsOneWidget);
    });

    testWidgets('the question form tags a question with a new topic and keeps its unit', (tester) async {
      final teacher = FakeTeacherQuizRepository();
      const original = BankQuestion(
        id: 'b1',
        type: QuestionType.trueFalse,
        stem: 'Mass is a vector.',
        defaultPoints: 1,
        isLocked: false,
        unitId: 'unit-1',
        difficulty: 'Hard',
        options: [BankOption(text: 'True', isCorrect: false), BankOption(text: 'False', isCorrect: true)],
      );
      QuestionDraft? saved;
      await pumpScreen(
        tester,
        Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    saved = await Navigator.of(context).push<QuestionDraft>(
                      MaterialPageRoute(
                        builder:
                            (_) => QuestionFormScreen(
                              initial: original,
                              loadTopics: () => teacher.topics('course-1'),
                              createTopic: (name) => teacher.createTopic('course-1', name),
                            ),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('No topic').hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('No topic'), findsOneWidget);
      await tester.tap(find.text('No topic'));
      await tester.pumpAndSettle();
      expect(find.text('Forces'), findsWidgets); // existing topics are offered
      await tester.tap(find.text('Forces').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('New topic'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New topic'));
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)), 'Energy');
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(teacher.createdTopics, ['Energy']);
      expect(find.text('Energy'), findsOneWidget); // the new topic is selected

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved?.topicId, 'topic-1');
      expect(saved?.toJson()['unitId'], 'unit-1');
      expect(saved?.toJson()['difficulty'], 'Hard');
    });
  });
}
