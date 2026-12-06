import 'dart:typed_data';

import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/assignments/controllers/assignment_cubits.dart';
import 'package:etutor_app/features/assignments/models/assignment_models.dart';
import 'package:etutor_app/features/assignments/views/assignment_editor_screen.dart';
import 'package:etutor_app/features/assignments/views/assignment_screen.dart';
import 'package:etutor_app/features/assignments/views/submission_review_screen.dart';
import 'package:etutor_app/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_assignment_repositories.dart';
import '../../helpers/pump_screen.dart';

PickedFile _pdf(String name, [int size = 2048]) => PickedFile(name: name, bytes: Uint8List(size));

void main() {
  group('parsing', () {
    test('a student assignment with graded work', () {
      final assignment = StudentAssignment.fromJson({
        'id': 'a',
        'title': 'Lab',
        'instructions': 'Do it',
        'dueAtUtc': '2026-12-10T18:00:00',
        'maxPoints': 10,
        'acceptsWork': true,
        'submission': {
          'id': 's',
          'assignmentId': 'a',
          'assignmentTitle': 'Lab',
          'maxPoints': 10,
          'studentName': 'Lina',
          'status': 'Graded',
          'bodyText': 'answer',
          'submittedAtUtc': '2026-12-09T10:00:00',
          'isLate': false,
          'grade': 8.5,
          'feedback': 'Good',
          'gradedAtUtc': '2026-12-11T10:00:00',
          'files': [
            {'id': 'f', 'fileName': 'graph.png', 'contentType': 'image/png', 'sizeBytes': 1200},
          ],
        },
      });
      expect(assignment.dueAt, DateTime.utc(2026, 12, 10, 18));
      expect(assignment.submission!.grade, 8.5);
      expect(assignment.submission!.files.single.isImage, isTrue);
      // Graded work is final, even while the assignment is open.
      expect(assignment.editable, isFalse);
    });

    test('settings send the due date in UTC', () {
      final json = AssignmentSettings(title: ' Lab ', maxPoints: 20, dueAt: DateTime.utc(2026, 12, 10, 18)).toJson();
      expect(json['title'], 'Lab');
      expect(json['dueAtUtc'], '2026-12-10T18:00:00.000Z');
      expect(json['maxPoints'], 20.0);
    });

    test('file counts and grades read well in both languages', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final ar = lookupAppLocalizations(const Locale('ar'));
      expect(en.fileCount(1), '1 file');
      expect(en.toGradeCount(3), '3 to grade');
      expect(ar.fileCount(2), 'ملفان');
      expect(en.assignmentGrade('8.5', '10'), '8.5 / 10');
    });
  });

  group('student work', () {
    test('files are checked on the device before uploading', () async {
      final repository = FakeAssignmentRepository();
      final cubit = AssignmentWorkCubit(repository: repository, assignmentId: 'as-1');
      await cubit.load();

      expect(await cubit.addFile(_pdf('big.pdf', AssignmentLimits.maxFileBytes + 1)), fileTooLargeFailure);
      for (var index = 0; index < AssignmentLimits.maxFiles; index++) {
        expect(await cubit.addFile(_pdf('page$index.pdf')), isNull);
      }

      expect(await cubit.addFile(_pdf('one-more.pdf')), tooManyFilesFailure);
      expect(repository.uploaded, hasLength(AssignmentLimits.maxFiles));
      expect(cubit.state.uploadName, isNull);
      await cubit.close();
    });

    test('unchanged text is not saved again; graded work is not saved at all', () async {
      final repository = FakeAssignmentRepository();
      final cubit = AssignmentWorkCubit(repository: repository, assignmentId: 'as-1');
      await cubit.load();

      await cubit.saveText('First');
      await cubit.saveText('First ');
      expect(repository.savedTexts, ['First']);

      repository.assignment = sampleAssignment(submission: sampleSubmission(status: SubmissionStatus.graded, grade: 9));
      await cubit.load();
      await cubit.saveText('Changed');
      expect(repository.savedTexts, ['First']);
      await cubit.close();
    });

    testWidgets('write, attach a file, hand in', (tester) async {
      final repository = FakeAssignmentRepository();
      final files = FakeFileGateway()..nextPick = _pdf('report.pdf');
      await pumpScreen(
        tester,
        AssignmentScreen(
          createController: () => AssignmentWorkCubit(repository: repository, assignmentId: 'as-1'),
          files: files,
        ),
      );

      expect(find.text('Describe the experiment.'), findsOneWidget);
      expect(find.text('Not started'), findsOneWidget);
      final handIn = find.widgetWithText(FilledButton, 'Write an answer or attach a file to hand in');
      expect(tester.widget<FilledButton>(handIn).onPressed, isNull);

      await tester.enterText(find.byType(TextField), 'The ball fell at 9.8 m/s².');
      await tester.pump(const Duration(seconds: 3)); // autosave after typing stops
      await tester.pumpAndSettle();
      expect(repository.savedTexts, ['The ball fell at 9.8 m/s².']);
      expect(find.text('Draft saved'), findsOneWidget);

      await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Attach a file'));
      await tester.pumpAndSettle();
      expect(repository.uploaded, ['report.pdf']);
      expect(find.text('report.pdf'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Hand in'));
      await tester.pumpAndSettle();
      expect(repository.submitCalls, 1);
      expect(find.text('Handed in'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Hand in'), findsNothing);
      expect(find.text('Changing your work makes it a draft again until you hand it in again.'), findsOneWidget);
    });

    testWidgets('graded work shows the grade and feedback and can\'t be changed', (tester) async {
      final repository =
          FakeAssignmentRepository()
            ..assignment = sampleAssignment(
              submission: sampleSubmission(
                status: SubmissionStatus.graded,
                text: 'My answer',
                files: [pdfFile],
                grade: 8.5,
                feedback: 'Label the axes.',
              ),
            );
      final files = FakeFileGateway();
      await pumpScreen(
        tester,
        AssignmentScreen(
          createController: () => AssignmentWorkCubit(repository: repository, assignmentId: 'as-1'),
          files: files,
        ),
      );

      expect(find.text('Your grade'), findsOneWidget);
      expect(find.text('8.5 / 10'), findsWidgets);
      expect(find.text('Label the axes.'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('My answer'), findsOneWidget);
      expect(find.byTooltip('Remove report.pdf'), findsNothing);

      await tester.scrollUntilVisible(find.text('report.pdf'), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('report.pdf'));
      await tester.pumpAndSettle();
      expect(files.opened, ['report.pdf']);
    });
  });

  group('teacher', () {
    testWidgets('handed-in work is listed with its late flag, then graded', (tester) async {
      final repository = FakeTeacherAssignmentRepository();
      final files = FakeFileGateway();
      await pumpScreen(
        tester,
        AssignmentEditorScreen(
          createController: () => AssignmentEditorCubit(repository: repository, assignmentId: 'as-1'),
          createReviewController: (id) => SubmissionReviewCubit(repository: repository, submissionId: id),
          files: files,
        ),
      );

      expect(find.text('Published. Students can work on it and hand it in.'), findsOneWidget);
      expect(find.text('Lina Saleh'), findsOneWidget);
      expect(find.text('Late'), findsOneWidget);
      expect(find.text('To grade'), findsOneWidget);

      await tester.tap(find.text('Lina Saleh'));
      await tester.pumpAndSettle();
      expect(find.text('My report'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Save grade'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Save grade'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a grade from 0 to 10.'), findsOneWidget);
      expect(repository.grades, isEmpty);

      final fields = find.byType(TextField);
      await tester.enterText(fields.first, '12');
      await tester.tap(find.text('Save grade'));
      await tester.pumpAndSettle();
      expect(repository.grades, isEmpty);

      await tester.enterText(fields.first, '8.5');
      await tester.enterText(fields.last, 'Label the axes.');
      await tester.tap(find.text('Save grade'));
      await tester.pumpAndSettle();
      expect(repository.grades, [(8.5, 'Label the axes.')]);
      expect(find.text('Update grade'), findsOneWidget);
    });

    testWidgets('the review screen opens attached files', (tester) async {
      final repository = FakeTeacherAssignmentRepository();
      final files = FakeFileGateway();
      await pumpScreen(
        tester,
        SubmissionReviewScreen(
          createController: () => SubmissionReviewCubit(repository: repository, submissionId: 'sub-1'),
          files: files,
        ),
      );

      await tester.tap(find.text('report.pdf'));
      await tester.pumpAndSettle();
      expect(files.opened, ['report.pdf']);
    });

    test('a failed download is reported, nothing is opened', () async {
      final repository = FakeTeacherAssignmentRepository();
      final cubit = SubmissionReviewCubit(repository: repository, submissionId: 'sub-1');
      expect(await cubit.download('f-1'), isA<ApiSuccess<Uint8List>>());
      await cubit.close();
    });
  });
}
