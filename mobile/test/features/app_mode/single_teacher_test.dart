import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/design_system/components/app_text_field.dart';
import 'package:etutor_app/features/app_mode/models/app_mode.dart';
import 'package:etutor_app/features/auth/models/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_auth_repository.dart';
import '../../helpers/test_app.dart';

/// Single-teacher mode (D43): one math teacher in Oman, the bilingual curriculum, student-only sign-up.
AppMode _oman({String? teacherId = 't-1'}) => AppMode(
  teacherSignupOpen: false,
  singleTeacher: SingleTeacherPlan(
    countryCode: 'OM',
    countryName: 'Oman',
    timeZoneId: 'Asia/Muscat',
    curriculumId: 11,
    curriculumName: 'Omani Bilingual Schools',
    subjectId: 1,
    subjectName: 'Mathematics',
    teacherId: teacherId,
  ),
);

Future<void> _tapText(WidgetTester tester, String text) async {
  final target = find.text(text).hitTestable();
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 100, scrollable: find.byType(Scrollable).first);
  }
  await tester.tap(target.last);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String label, String value) async {
  final field = find.descendant(of: find.widgetWithText(AppTextField, label), matching: find.byType(TextField));
  if (field.evaluate().isEmpty) {
    await tester.scrollUntilVisible(field, 100, scrollable: find.byType(Scrollable).first);
  }
  await tester.enterText(field.first, value);
}

Future<TestApp> _signedInStudent(WidgetTester tester, AppMode mode) {
  final auth = FakeAuthRepository()..refreshResult = const ApiSuccess(AuthSession(tokens: tokensB, user: studentUser));
  return TestApp.pump(tester, auth: auth, appMode: mode, savedTokens: tokensA);
}

void main() {
  testWidgets('the welcome screen offers only student sign-up and sign-in', (tester) async {
    await TestApp.pump(tester, appMode: _oman());

    expect(find.text('Create a student account'), findsOneWidget);
    expect(find.text('I already have an account'), findsOneWidget);
    expect(find.text("I'm a teacher"), findsNothing);
    expect(find.text("I'm a student"), findsNothing);
  });

  testWidgets('student sign-up asks only for the grade, then creates an Omani bilingual math student', (tester) async {
    final app = await TestApp.pump(tester, appMode: _oman());

    await _tapText(tester, 'Create a student account');
    expect(find.text('Step 1 of 2'), findsOneWidget);
    expect(find.text('Jordan'), findsNothing, reason: 'no country or curriculum step');

    await _tapText(tester, 'Grade 11');
    expect(find.text('Subject'), findsOneWidget);
    expect(find.text('Mathematics'), findsOneWidget);
    expect(find.text('Physics'), findsNothing, reason: 'the subject is fixed, not offered');
    await _tapText(tester, 'Continue');

    expect(find.text('Step 2 of 2'), findsOneWidget);
    expect(
      find.text("Curriculum: Omani Bilingual Schools. It can't be changed after you create your account."),
      findsOneWidget,
    );
    await _enter(tester, 'Your name', 'Maryam');
    await _enter(tester, 'Email', 'maryam@etutor.test');
    await _enter(tester, 'Password', 'Correct-horse-42');
    await _tapText(tester, 'Create account');

    final sent = app.auth.lastStudentRegistration!;
    expect((sent.countryCode, sent.curriculumId, sent.gradeLevelId, sent.streamId), ('OM', 11, 111, null));
    expect(sent.subjectIds, [1]);
    expect(sent.timeZoneId, 'Asia/Muscat');
  });

  testWidgets("students get a Courses tab with the teacher's courses instead of Discover", (tester) async {
    await _signedInStudent(tester, _oman());

    expect(find.text('Courses'), findsOneWidget);
    expect(find.text('Discover'), findsNothing);
    await _tapText(tester, 'Courses');
    expect(find.text('Khaled'), findsWidgets, reason: "the teacher's page with their courses");
  });

  testWidgets("the Courses tab says the courses are coming before the teacher's account exists", (tester) async {
    await _signedInStudent(tester, _oman(teacherId: null));

    await _tapText(tester, 'Courses');
    expect(find.text("Your teacher's courses will appear here soon."), findsOneWidget);
  });

  testWidgets('My learning points to Courses, and the profile has no country choice', (tester) async {
    await _signedInStudent(tester, _oman());

    expect(find.text('See courses'), findsOneWidget);
    await _tapText(tester, 'Profile');
    await _tapText(tester, 'Edit profile');
    expect(find.text('Country'), findsNothing);
  });
}
