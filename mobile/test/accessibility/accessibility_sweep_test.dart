import 'package:etutor_app/app/routes.dart';
import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/app_mode/models/app_mode.dart';
import 'package:etutor_app/features/auth/models/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_auth_repository.dart';
import '../helpers/test_app.dart';

/// Phase 7b.2: every main screen, as students and teachers see it, in English and Arabic, must meet Flutter's
/// tap-target (48 dp) and text-contrast guidelines and still lay out at 200% text. Screen readers are not supported
/// (D40), so the labelled-controls guideline is not checked.
///
/// The video player is left out: its WebView can't run in widget tests.

const _studentRoutes = <String>[
  AppRoutes.learning,
  AppRoutes.discover,
  AppRoutes.studentSchedule,
  AppRoutes.studentProfile,
  AppRoutes.settings,
  AppRoutes.editProfile,
  AppRoutes.editStudy,
  AppRoutes.accountData,
  AppRoutes.verifyEmail,
  '/s/teachers/t-1',
  '/s/courses/c-1',
  '/s/lessons/l-1',
  '/s/quizzes/quiz-1',
  '/s/assignments/as-1',
  '/s/courses/c-1/performance',
  '/s/courses/c-1/book',
];

const _teacherRoutes = <String>[
  AppRoutes.teacherCourses,
  AppRoutes.newCourse,
  AppRoutes.requests,
  AppRoutes.teacherSchedule,
  AppRoutes.availability,
  AppRoutes.teacherAccount,
  AppRoutes.editTeaching,
  '/t/courses/c-1',
  '/t/lessons/l-1',
  '/t/quizzes/quiz-1',
  '/t/assignments/as-1',
  '/t/courses/c-1/performance',
  '/t/courses/c-1/topics',
];

const _signedOutRoutes = <String>[
  AppRoutes.welcome,
  AppRoutes.signIn,
  AppRoutes.forgotPassword,
  AppRoutes.studentSignup,
  AppRoutes.teacherSignup,
];

enum _Role { signedOut, student, teacher }

/// A small Android phone (360 x 800 dp).
void _phone(WidgetTester tester, {double textScale = 1}) {
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _open(
  WidgetTester tester,
  String route, {
  required String language,
  required _Role role,
  AppMode mode = AppMode.multiTeacher,
}) async {
  // Signing in adopts the language saved in the profile (D20), so the user's language must match too.
  final user = (role == _Role.teacher ? teacherUser : studentUser).copyWith(preferredLanguage: language);
  final auth = FakeAuthRepository()..refreshResult = ApiSuccess(AuthSession(tokens: tokensB, user: user));
  final app = await TestApp.pump(
    tester,
    savedLanguage: language,
    auth: auth,
    savedTokens: role == _Role.signedOut ? null : tokensA,
    appMode: mode,
  );
  app.router.go(route);
  await tester.pumpAndSettle();
  // The screen under test really opened (no redirect to sign-in or home).
  expect(app.router.routerDelegate.currentConfiguration.uri.toString(), route);
}

Future<void> _expectGuidelines(WidgetTester tester) async {
  final problems = <String>[];
  for (final guideline in [androidTapTargetGuideline, textContrastGuideline]) {
    final result = await guideline.evaluate(tester);
    if (!result.passed) problems.add(result.reason ?? guideline.description);
  }
  expect(problems, isEmpty, reason: problems.join('\n'));
}

/// Single-teacher mode (D43): the screens that differ (welcome, the grade step, the Courses tab).
const _omanMode = AppMode(
  teacherSignupOpen: false,
  singleTeacher: SingleTeacherPlan(
    countryCode: 'OM',
    countryName: 'Oman',
    timeZoneId: 'Asia/Muscat',
    curriculumId: 11,
    curriculumName: 'Omani Bilingual Schools',
    subjectId: 1,
    subjectName: 'Mathematics',
    teacherId: 't-1',
  ),
);

void main() {
  for (final language in ['en', 'ar']) {
    for (final (role, routes, mode, label) in [
      (_Role.signedOut, _signedOutRoutes, AppMode.multiTeacher, ''),
      (_Role.student, _studentRoutes, AppMode.multiTeacher, ''),
      (_Role.teacher, _teacherRoutes, AppMode.multiTeacher, ''),
      (_Role.signedOut, const [AppRoutes.welcome, AppRoutes.studentSignup], _omanMode, ' · single teacher'),
      (_Role.student, const [AppRoutes.discover, AppRoutes.learning], _omanMode, ' · single teacher'),
    ]) {
      group('${role.name} · $language$label', () {
        for (final route in routes) {
          testWidgets('$route meets the guidelines', (tester) async {
            final handle = tester.ensureSemantics();
            _phone(tester);
            await _open(tester, route, language: language, role: role, mode: mode);
            await _expectGuidelines(tester);
            handle.dispose();
          });

          testWidgets('$route lays out at 200% text', (tester) async {
            _phone(tester, textScale: 2);
            await _open(tester, route, language: language, role: role, mode: mode);
            // An overflow fails the test on its own, with the widget that overflowed.
            expect(find.byType(Scaffold), findsWidgets);
          });
        }
      });
    }
  }
}
