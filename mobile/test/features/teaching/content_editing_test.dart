import 'dart:typed_data';

import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/design_system/components/app_markdown.dart';
import 'package:etutor_app/features/assignments/models/assignment_models.dart';
import 'package:etutor_app/features/content/models/content_models.dart';
import 'package:etutor_app/features/teaching/controllers/teacher_courses_cubit.dart';
import 'package:etutor_app/features/teaching/models/teaching_models.dart';
import 'package:etutor_app/features/teaching/views/course_editor_screen.dart';
import 'package:etutor_app/features/teaching/views/lesson_editor_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_assignment_repositories.dart';
import '../../helpers/fake_content_repositories.dart';
import '../../helpers/pump_screen.dart';

/// Phone-sized, so menus, dialogs and the pinned button leave room for the content.
void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _tap(WidgetTester tester, String text) async {
  // Scroll until the text can really be tapped (not just built, and not under the pinned button).
  final target = find.text(text).hitTestable();
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 100, scrollable: find.byType(Scrollable).first);
  }
  await tester.tap(target.last);
  await tester.pumpAndSettle();
}

const _course = TeacherCourse(
  id: 'c-1',
  title: 'Physics 12',
  description: 'Mechanics for Tawjihi',
  contentLanguage: 'ar',
  status: ContentStatus.draft,
  subjectName: 'Physics',
  gradeLevelName: 'Grade 12',
  units: [
    TeacherUnit(
      id: 'u-1',
      title: 'Motion',
      description: 'Speed and velocity',
      status: ContentStatus.draft,
      lessons: [
        TeacherLesson(id: 'l-1', title: 'Speed', status: ContentStatus.draft, resourceCount: 0),
        TeacherLesson(id: 'l-2', title: 'Velocity', status: ContentStatus.draft, resourceCount: 0),
      ],
    ),
    TeacherUnit(id: 'u-2', title: 'Forces', status: ContentStatus.draft, lessons: []),
  ],
);

void main() {
  group('lesson notes (Markdown)', () {
    Future<List<String>> pumpNotes(WidgetTester tester, String notes) async {
      _phone(tester);
      final tapped = <String>[];
      // Inside the Arabic (right-to-left) layout, as students in Arabic see it.
      await pumpScreen(
        tester,
        Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: AppMarkdown(data: notes, onTapLink: tapped.add),
          ),
        ),
      );
      return tapped;
    }

    testWidgets('renders headings, emphasis, lists and links; HTML stays text', (tester) async {
      final tapped = await pumpNotes(
        tester,
        '# Forces\n\nA **force** is a *push* or pull.\n\n- Mass\n- Acceleration\n\n1. Draw\n2. Solve\n\n'
        '[PhET](https://phet.colorado.edu) <script>alert(1)</script>',
      );

      expect(find.bySemanticsLabel('Forces'), findsOneWidget);
      expect(find.textContaining('A force is a push or pull.', findRichText: true), findsOneWidget);
      expect(find.text('•'), findsNWidgets(2));
      expect(find.text('2.'), findsOneWidget);
      expect(find.textContaining('<script>alert(1)</script>', findRichText: true), findsOneWidget);

      final link = find.textContaining('PhET', findRichText: true);
      await tester.tapOnText(find.textRange.ofSubstring('PhET'));
      expect(link, findsOneWidget);
      expect(tapped, ['https://phet.colorado.edu']);
    });

    testWidgets('an English paragraph reads left to right inside Arabic notes', (tester) async {
      await pumpNotes(tester, 'قانون نيوتن الثاني\n\nNewton second law\n\n- Mass in kilograms');
      final english = tester.widget<RichText>(
        find.byWidgetPredicate((widget) => widget is RichText && widget.text.toPlainText() == 'Newton second law'),
      );
      final arabic = tester.widget<RichText>(
        find.byWidgetPredicate((widget) => widget is RichText && widget.text.toPlainText() == 'قانون نيوتن الثاني'),
      );
      expect(english.textDirection, TextDirection.ltr);
      expect(arabic.textDirection, TextDirection.rtl);
      // The English list item's bullet sits on its left.
      final bullet = tester.getTopLeft(find.text('•'));
      final item = tester.getTopLeft(find.textContaining('Mass in kilograms', findRichText: true));
      expect(bullet.dx, lessThan(item.dx));
    });
  });

  group('lesson editor', () {
    Future<(FakeTeachingRepository, FakeFileGateway)> pumpEditor(WidgetTester tester) async {
      _phone(tester);
      final teaching = FakeTeachingRepository();
      final files =
          FakeFileGateway()
            ..nextPick = PickedFile(name: 'Worked examples.pdf', bytes: Uint8List.fromList([0x25, 0x50, 0x44, 0x46]));
      await pumpScreen(
        tester,
        LessonEditorScreen(
          createController: () => LessonEditorCubit(repository: teaching, lessonId: 'l-1'),
          files: files,
        ),
      );
      return (teaching, files);
    }

    testWidgets('a teacher uploads a PDF with a title, and opens one', (tester) async {
      final (teaching, files) = await pumpEditor(tester);

      await _tap(tester, 'Add PDF');
      expect(files.lastExtensions, ['pdf']);
      expect(find.text('Worked examples'), findsOneWidget, reason: 'title prefilled from the file name');
      await _tap(tester, 'Upload');

      expect(teaching.documents, [('Worked examples', true, 'Worked examples.pdf')]);
      expect(find.byType(LinearProgressIndicator), findsNothing, reason: 'progress dialog closed');

      await _tap(tester, 'Worksheet');
      expect(teaching.downloads, ['r-2']);
      expect(files.opened, ['sheet.pdf']);
    });

    testWidgets('resources move up and down', (tester) async {
      final (teaching, _) = await pumpEditor(tester);

      await tester.scrollUntilVisible(
        find.text('Worksheet').hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Show menu').first);
      await tester.pumpAndSettle();
      expect(find.text('Move up'), findsNothing, reason: 'already first');
      await _tap(tester, 'Move down');

      expect(teaching.moves, [('r-1', 1)]);
    });

    testWidgets('notes preview renders the Markdown', (tester) async {
      await pumpEditor(tester);
      final notes = find.widgetWithText(TextField, 'F = ma');
      await tester.scrollUntilVisible(notes.hitTestable(), 100, scrollable: find.byType(Scrollable).first);
      await tester.enterText(notes, '## Key idea\n\n**Force** = mass × acceleration');
      await _tap(tester, 'Preview');

      expect(find.textContaining('Key idea', findRichText: true), findsOneWidget);
      expect(find.byType(AppMarkdown), findsOneWidget);
    });
  });

  group('course editor', () {
    Future<FakeTeachingRepository> pumpCourse(WidgetTester tester) async {
      _phone(tester);
      final teaching = FakeTeachingRepository()..courseResult = const ApiSuccess(_course);
      await pumpScreen(
        tester,
        CourseEditorScreen(createController: () => CourseEditorCubit(repository: teaching, courseId: 'c-1')),
      );
      return teaching;
    }

    testWidgets('course details are edited in a dialog', (tester) async {
      final teaching = await pumpCourse(tester);
      expect(find.text('Mechanics for Tawjihi'), findsOneWidget);
      expect(find.text('Taught in Arabic'), findsOneWidget);

      await _tap(tester, 'Edit');
      await tester.enterText(find.widgetWithText(TextField, 'Mechanics for Tawjihi'), 'Mechanics and energy');
      await _tap(tester, 'English');
      await _tap(tester, 'Save');

      final edit = teaching.courseEdits.single;
      expect((edit.title, edit.description, edit.contentLanguage), ('Physics 12', 'Mechanics and energy', 'en'));
    });

    testWidgets('units are edited and moved; lessons move within their unit', (tester) async {
      final teaching = await pumpCourse(tester);
      expect(find.text('Speed and velocity'), findsOneWidget, reason: 'unit description shown');

      // Unit "Motion": its menu is the first one after the course card.
      await tester.tap(find.byTooltip('Show menu').first);
      await tester.pumpAndSettle();
      expect(find.text('Move up'), findsNothing);
      await _tap(tester, 'Edit');
      await tester.enterText(find.widgetWithText(TextField, 'Motion'), 'Kinematics');
      await _tap(tester, 'Save');
      expect(teaching.unitEdits, [('u-1', 'Kinematics', 'Speed and velocity')]);

      await tester.tap(find.byTooltip('Show menu').first);
      await tester.pumpAndSettle();
      await _tap(tester, 'Move down');
      // Lesson "Velocity" (second in its unit) moves up.
      await tester.tap(find.byTooltip('Show menu').at(2));
      await tester.pumpAndSettle();
      await _tap(tester, 'Move up');

      expect(teaching.moves, [('u-1', 1), ('l-2', 0)]);
    });
  });
}
