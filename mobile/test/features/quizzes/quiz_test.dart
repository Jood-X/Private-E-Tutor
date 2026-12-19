import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/content/models/content_models.dart';
import 'package:etutor_app/features/quizzes/controllers/attempt_cubit.dart';
import 'package:etutor_app/features/quizzes/controllers/teacher_quiz_cubits.dart';
import 'package:etutor_app/features/quizzes/models/quiz_models.dart';
import 'package:etutor_app/features/quizzes/views/attempt_screen.dart';
import 'package:etutor_app/features/quizzes/views/course_quizzes_section.dart';
import 'package:etutor_app/features/quizzes/views/question_form_screen.dart';
import 'package:etutor_app/features/quizzes/views/quiz_editor_screen.dart';
import 'package:etutor_app/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_quiz_repositories.dart';
import '../../helpers/pump_screen.dart';

void main() {
  group('parsing and labels', () {
    test('an attempt from the API, with review', () {
      final attempt = Attempt.fromJson({
        'id': 'a-1',
        'assessmentId': 'q-1',
        'title': 'Forces',
        'attemptNumber': 2,
        'status': 'AutoSubmitted',
        'deadlineAtUtc': '2026-11-30T10:00:00',
        'maxScore': 3,
        'score': 1.5,
        'percent': 50,
        'passed': false,
        'reviewAvailable': true,
        'questions': [
          {
            'questionId': 'x',
            'type': 'MultipleChoice',
            'stem': 'Pick two',
            'points': 1.5,
            'options': [
              {'id': 'o1', 'text': 'A', 'isCorrect': true},
              {'id': 'o2', 'text': 'B', 'isCorrect': false},
            ],
            'selectedOptionIds': ['o1'],
            'isCorrect': false,
            'pointsAwarded': 0,
            'explanation': 'Because.',
          },
        ],
      });
      expect(attempt.isSubmitted, isTrue);
      expect(attempt.status, AttemptStatus.autoSubmitted);
      expect(attempt.deadline, DateTime.utc(2026, 11, 30, 10));
      expect(attempt.answeredCount, 1);
      expect(attempt.questions.single.type, QuestionType.multipleChoice);
      expect(attempt.questions.single.options.first.isCorrect, isTrue);
    });

    test('points drop trailing zeros', () {
      expect(formatPoints(3), '3');
      expect(formatPoints(2.5), '2.5');
      expect(formatPoints(1.25), '1.25');
    });

    test('quiz settings send the API names', () {
      final json =
          const QuizSettings(
            kind: AssessmentKind.exam,
            title: '  Mock  ',
            reviewPolicy: ReviewPolicy.never,
            timeLimitMinutes: 30,
          ).toJson();
      expect(json['kind'], 'Exam');
      expect(json['title'], 'Mock');
      expect(json['reviewPolicy'], 'Never');
      expect(json['timeLimitMinutes'], 30);
    });

    test('counts use the right plural forms in both languages', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final ar = lookupAppLocalizations(const Locale('ar'));
      expect(en.quizQuestionCount(1), '1 question');
      expect(en.quizQuestionCount(5), '5 questions');
      expect(en.confirmSubmitQuiz(2), '2 questions are unanswered. Submit anyway?');
      expect(ar.quizQuestionCount(2), 'سؤالان');
      expect(ar.quizAttemptsLeft(3), '3 محاولات متبقية');
    });
  });

  group('taking a quiz', () {
    test('single choice replaces the choice; multiple choice toggles it', () async {
      final quizzes =
          FakeQuizRepository()
            ..startResult = ApiSuccess(
              sampleAttempt(
                questions: [attemptQuestion('q1'), attemptQuestion('q2', type: QuestionType.multipleChoice)],
              ),
            );
      final cubit = AttemptCubit(repository: quizzes, quizId: 'quiz-1');
      await cubit.start();

      await cubit.choose('q1', 'q1-a');
      await cubit.choose('q1', 'q1-b');
      expect(quizzes.answers.last.$2, ['q1-b']);

      await cubit.choose('q2', 'q2-a');
      await cubit.choose('q2', 'q2-c');
      expect(quizzes.answers.last.$2, ['q2-a', 'q2-c']);
      await cubit.choose('q2', 'q2-a');
      expect(quizzes.answers.last.$2, ['q2-c']);
      expect(cubit.state.saving, isEmpty);
      await cubit.close();
    });

    test('a failed save restores the previous choice', () async {
      final quizzes = FakeQuizRepository()..onAnswer = (_, _) => const ApiError(serverFailure);
      final cubit = AttemptCubit(repository: quizzes, quizId: 'quiz-1');
      await cubit.start();

      final failure = await cubit.choose('q1', 'q1-a');

      expect(failure, serverFailure);
      expect(cubit.state.attempt.value!.questions.first.selected, isEmpty);
      await cubit.close();
    });

    test('when time is up the attempt is reloaded to show the result', () async {
      final quizzes =
          FakeQuizRepository()
            ..onAnswer = ((_, _) => const ApiError(timeUpFailure))
            ..attemptResult = ApiSuccess(sampleAttempt(status: AttemptStatus.autoSubmitted, score: 0));
      final cubit = AttemptCubit(repository: quizzes, quizId: 'quiz-1');
      await cubit.start();

      final failure = await cubit.choose('q1', 'q1-a');

      expect(failure, timeUpFailure);
      expect(cubit.state.attempt.value!.status, AttemptStatus.autoSubmitted);
      await cubit.close();
    });

    testWidgets('answer, move on, confirm submit and see the reviewed result', (tester) async {
      final quizzes =
          FakeQuizRepository()
            ..submitResult = ApiSuccess(
              sampleAttempt(
                status: AttemptStatus.submitted,
                score: 1,
                passed: true,
                reviewAvailable: true,
                questions: [
                  attemptQuestion('q1', selected: ['q1-a'], isCorrect: true, withKey: true, explanation: 'Newton.'),
                  attemptQuestion('q2', withKey: true),
                ],
              ),
            );
      await pumpScreen(tester, AttemptScreen(createController: () => AttemptCubit(repository: quizzes, quizId: 'q')));

      expect(find.text('Question 1 of 2'), findsOneWidget);
      await tester.tap(find.text('Option A'));
      await tester.pumpAndSettle();
      expect(find.text('Answer saved'), findsOneWidget);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Question 2 of 2'), findsOneWidget);

      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();
      expect(find.text('1 question is unanswered. Submit anyway?'), findsOneWidget);
      await tester.tap(find.text('Submit').last);
      await tester.pumpAndSettle();

      expect(quizzes.submitCalls, 1);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('Passed'), findsOneWidget);
      expect(find.text('Newton.'), findsOneWidget);
      expect(find.text('Not answered'), findsOneWidget);
    });

    testWidgets('a timed attempt shows the countdown', (tester) async {
      final quizzes =
          FakeQuizRepository()
            ..startResult = ApiSuccess(
              sampleAttempt(deadline: DateTime.now().toUtc().add(const Duration(minutes: 10))),
            );
      await pumpScreen(tester, AttemptScreen(createController: () => AttemptCubit(repository: quizzes, quizId: 'q')));
      await tester.pump(const Duration(seconds: 1));

      expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
      expect(find.textContaining(RegExp(r'^(9|10):\d\d$')), findsOneWidget);
      // Leave the screen so the timer is cancelled.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a hidden review shows only the score', (tester) async {
      final quizzes =
          FakeQuizRepository()..startResult = ApiSuccess(sampleAttempt(status: AttemptStatus.submitted, score: 2));
      await pumpScreen(tester, AttemptScreen(createController: () => AttemptCubit(repository: quizzes, quizId: 'q')));

      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('Your teacher hasn\'t made the answers available for review.'), findsOneWidget);
      expect(find.text('Option A'), findsNothing);
    });

    testWidgets('quiz cards offer start, resume or nothing', (tester) async {
      final quizzes =
          FakeQuizRepository()
            ..quizzesResult = const ApiSuccess([
              studentQuiz,
              StudentQuiz(
                id: 'quiz-2',
                kind: AssessmentKind.exam,
                title: 'Mock exam 1',
                instructions: '',
                questionCount: 1,
                maxPoints: 1,
                attemptsUsed: 1,
                canStart: false,
                maxAttempts: 1,
              ),
            ]);
      await pumpScreen(
        tester,
        Scaffold(
          body: BlocProvider(
            create: (_) => CourseQuizzesCubit(repository: quizzes, courseId: 'c-1')..load(),
            child: const SingleChildScrollView(child: CourseQuizzesSection()),
          ),
        ),
      );

      expect(find.text('Forces quiz'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('No attempts left'), findsWidgets);
    });
  });

  group('building a quiz', () {
    test('adding from the bank and editing a locked question keep the order', () async {
      final teacher =
          FakeTeacherQuizRepository()
            ..bankQuestions = [bankQuestion('b1', isLocked: true), bankQuestion('b2'), bankQuestion('b3')];
      final cubit = QuizEditorCubit(repository: teacher, quizId: 'quiz-1');
      await cubit.load();

      expect(await cubit.addFromBank([teacher.bankQuestions[0], teacher.bankQuestions[1]]), isNull);
      expect(cubit.state.value!.questions.map((item) => item.question.id), ['b1', 'b2']);

      const draft = QuestionDraft(
        type: QuestionType.trueFalse,
        stem: 'Edited',
        points: 2,
        options: [BankOption(text: 'True', isCorrect: true), BankOption(text: 'False', isCorrect: false)],
      );
      expect(await cubit.editQuestion('b1', draft), isNull);
      expect(cubit.state.value!.questions.map((item) => item.question.id), ['b1-copy', 'b2']);
      expect(cubit.state.value!.maxPoints, 3);

      expect(await cubit.removeQuestion('b2'), isNull);
      expect(cubit.state.value!.questions.map((item) => item.question.id), ['b1-copy']);
      await cubit.close();
    });

    test('a refused status change is returned and the quiz is unchanged', () async {
      final teacher = FakeTeacherQuizRepository()..statusFailure = timeUpFailure;
      final cubit = QuizEditorCubit(repository: teacher, quizId: 'quiz-1');
      await cubit.load();

      expect(await cubit.setStatus(ContentStatus.published), timeUpFailure);
      expect(cubit.state.value!.status, ContentStatus.draft);
      await cubit.close();
    });

    testWidgets('the question form checks its fields and returns a draft', (tester) async {
      QuestionDraft? saved;
      await pumpScreen(
        tester,
        Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    saved = await Navigator.of(
                      context,
                    ).push<QuestionDraft>(MaterialPageRoute(builder: (_) => const QuestionFormScreen()));
                  },
                  child: const Text('open'),
                ),
              ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('This field is required.'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Fill in every answer or remove the empty ones.'),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('True or false'));
      await tester.pumpAndSettle();
      expect(find.text('Add answer'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'The Earth is round.');
      await tester.tap(find.text('Hard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(saved?.type, QuestionType.trueFalse);
      expect(saved?.options.map((option) => (option.text, option.isCorrect)), [('True', true), ('False', false)]);
      expect(saved?.points, 1);
      expect(saved?.difficulty, 'Hard');
    });

    testWidgets('a quiz without questions can\'t be published; questions come from the bank', (tester) async {
      final teacher = FakeTeacherQuizRepository();
      await pumpScreen(
        tester,
        QuizEditorScreen(
          createController: () => QuizEditorCubit(repository: teacher, quizId: 'quiz-1'),
          createBankController: (courseId) => BankPickerCubit(repository: teacher, courseId: courseId),
          createResultsController: () => QuizResultsCubit(repository: teacher, quizId: 'quiz-1'),
        ),
      );

      final publish = find.widgetWithText(FilledButton, 'Publish quiz');
      expect(tester.widget<FilledButton>(publish).onPressed, isNull);
      expect(find.text('Add questions to this quiz before publishing it.'), findsOneWidget);

      await tester.tap(find.text('Add from question bank'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank question b2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add 1 question'));
      await tester.pumpAndSettle();

      expect(teacher.setCalls.single.map((item) => item.questionId), ['b2']);
      expect(find.text('1. Bank question b2'), findsOneWidget);
      expect(tester.widget<FilledButton>(publish).onPressed, isNotNull);

      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(teacher.quiz.status, ContentStatus.published);
      expect(find.text('Published. Unpublish it to change the questions.'), findsOneWidget);
    });
  });
}
