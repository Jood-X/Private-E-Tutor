import 'package:etutor_app/core/api/api_failure.dart';
import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/core/auth/token_store.dart';
import 'package:etutor_app/design_system/components/app_text_field.dart';
import 'package:etutor_app/features/account/controllers/language_sync.dart';
import 'package:etutor_app/features/auth/controllers/session_cubit.dart';
import 'package:etutor_app/features/auth/models/app_user.dart';
import 'package:etutor_app/features/auth/models/auth_repository.dart';
import 'package:etutor_app/features/settings/controllers/language_cubit.dart';
import 'package:etutor_app/features/settings/data/language_preferences.dart';
import 'package:etutor_app/features/settings/models/app_language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_account_repository.dart';
import '../../helpers/fake_auth_repository.dart';
import '../../helpers/test_app.dart';

Future<void> _tapText(WidgetTester tester, String text) async {
  // Scroll until the text can really be tapped: built (lists are lazy) and not under the pinned button.
  final target = find.text(text).hitTestable();
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, 100, scrollable: find.byType(Scrollable).first);
  }
  await tester.tap(target.last);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String label, String value) async {
  final field = find.descendant(of: find.widgetWithText(AppTextField, label), matching: find.byType(TextField));
  await tester.enterText(field.first, value);
}

Future<TestApp> _signedIn(WidgetTester tester, AppUser user) async {
  // Phone-sized, so rows aren't hidden behind the bottom navigation bar.
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final app = await TestApp.pump(tester, account: FakeAccountRepository(user: user));
  await app.session.startSession(AuthSession(tokens: tokensA, user: user));
  await tester.pumpAndSettle();
  return app;
}

const _unverifiedStudent = AppUser(
  id: 'u-1',
  email: 'lina@etutor.test',
  role: UserRole.student,
  displayName: 'Lina',
  preferredLanguage: 'en',
  timeZoneId: 'Asia/Amman',
  countryCode: 'JO',
  student: StudentStudy(curriculumId: 1, gradeLevelId: 112, streamId: 1, subjectIds: [1, 2]),
  emailVerified: false,
);

const _invalidCode = ApiFailure(
  kind: ApiFailureKind.validation,
  code: 'auth.invalid_code',
  statusCode: 400,
  errors: [ApiFieldError(code: 'auth.invalid_code', message: 'wrong', field: 'code')],
);

void main() {
  testWidgets('forgot password: email carries over, code and new password reset it, back to sign-in', (tester) async {
    final app = await TestApp.pump(tester);
    await _tapText(tester, 'I already have an account');
    await _enter(tester, 'Email', 'lina@etutor.test');
    await _tapText(tester, 'Forgot password?');

    expect(find.text('Reset your password'), findsOneWidget);
    await _tapText(tester, 'Send code');
    expect(app.auth.forgotEmails, ['lina@etutor.test']);
    expect(find.text('Choose a new password'), findsOneWidget);
    expect(find.textContaining('lina@etutor.test\u2069 has an account'), findsOneWidget);
    // The resend button waits for the cooldown.
    final resend = find.ancestor(of: find.textContaining('Send a new code in'), matching: find.byType(TextButton));
    expect(tester.widget<TextButton>(resend).onPressed, isNull);

    await _enter(tester, 'Code from the email', '12ab');
    await _tapText(tester, 'Set new password');
    expect(find.text('Enter the 6-digit code from the email.'), findsOneWidget);
    expect(app.auth.lastReset, isNull);

    await _enter(tester, 'Code from the email', '123456');
    await _enter(tester, 'New password', 'Fresh-start-2027');
    await _tapText(tester, 'Set new password');

    expect(app.auth.lastReset, (email: 'lina@etutor.test', code: '123456', newPassword: 'Fresh-start-2027'));
    expect(find.text('Password changed. Sign in with your new password.'), findsOneWidget);
    expect(find.text('Sign in'), findsWidgets);
  });

  testWidgets('forgot password: a wrong code is shown under the code field', (tester) async {
    final auth = FakeAuthRepository()..resetResult = const ApiError(_invalidCode);
    await TestApp.pump(tester, auth: auth);
    await _tapText(tester, 'I already have an account');
    await _tapText(tester, 'Forgot password?');
    await _enter(tester, 'Email', 'lina@etutor.test');
    await _tapText(tester, 'Send code');
    await _enter(tester, 'Code from the email', '000000');
    await _enter(tester, 'New password', 'Fresh-start-2027');
    await _tapText(tester, 'Set new password');

    expect(find.text('The code is wrong or has expired. Check it or ask for a new one.'), findsOneWidget);
    expect(find.text('Choose a new password'), findsOneWidget);
  });

  testWidgets('an unverified user confirms their email from the Profile banner', (tester) async {
    final app = await _signedIn(tester, _unverifiedStudent);
    await _tapText(tester, 'Profile');
    expect(find.text('Confirm your email. We sent a code to \u2068lina@etutor.test\u2069.'), findsOneWidget);

    await _tapText(tester, 'Enter code');
    await _tapText(tester, 'Send a new code');
    expect(app.account.resendCalls, 1);
    expect(find.text('We sent a new code.'), findsOneWidget, reason: 'confirmed inline, not over the button');

    await _enter(tester, 'Code from the email', '654321');
    await _tapText(tester, 'Confirm email');

    expect(app.account.codes, ['654321']);
    expect(app.session.state.user!.emailVerified, isTrue);
    expect(find.text('Your email is confirmed.'), findsOneWidget);
    expect(find.textContaining('Confirm your email.'), findsNothing);
  });

  testWidgets('edit profile saves the name and switches the app to the chosen language', (tester) async {
    final app = await _signedIn(tester, studentUser);
    await _tapText(tester, 'Profile');
    await _tapText(tester, 'Edit profile');

    expect(find.text('Times are shown in Asia/Amman.'), findsOneWidget);
    await _enter(tester, 'Your name', 'Lina Saleh');
    await _tapText(tester, 'United Arab Emirates');
    expect(find.text('Times are shown in Asia/Dubai.'), findsOneWidget, reason: 'follows the country');
    await _tapText(tester, 'Jordan');
    await _tapText(tester, 'العربية');
    await _tapText(tester, 'Save');

    final sent = app.account.profileUpdates.single;
    expect(
      (sent.displayName, sent.preferredLanguage, sent.countryCode, sent.timeZoneId),
      ('Lina Saleh', 'ar', 'JO', 'Asia/Amman'),
    );
    expect(app.session.state.user!.displayName, 'Lina Saleh');
    expect(find.text('مرحبًا، Lina Saleh'), findsOneWidget, reason: 'back on Profile, now in Arabic');
  });

  testWidgets('a teacher edits their teaching profile', (tester) async {
    final app = await _signedIn(tester, teacherUser);
    await _tapText(tester, 'حسابي');
    await _tapText(tester, 'ملف التدريس');
    await _enter(tester, 'نبذة عنك', 'Ten years of Tawjihi physics.');
    await tester.ensureVisible(find.byType(Switch));
    await tester.tap(find.byType(Switch));
    await _tapText(tester, 'حفظ');

    final sent = app.account.teachingUpdates.single;
    expect((sent.headline, sent.bio, sent.isAcceptingStudents), ('Physics', 'Ten years of Tawjihi physics.', false));
    expect(app.session.state.user!.teacher!.isAcceptingStudents, isFalse);
  });

  testWidgets('a student edits study details within their curriculum', (tester) async {
    final app = await _signedIn(tester, studentUser);
    await _tapText(tester, 'Profile');
    await _tapText(tester, 'Study details');

    expect(find.text('Jordanian Tawjihi'), findsOneWidget);
    // The curriculum is fixed after sign-up (D42); only grade, stream and subjects change here.
    expect(find.textContaining("can't be changed here"), findsOneWidget);
    await _tapText(tester, 'Mathematics');
    await _tapText(tester, 'Save');

    final sent = app.account.studyUpdates.single;
    expect((sent.curriculumId, sent.gradeLevelId, sent.streamId), (1, 112, 1));
    expect(sent.subjectIds, [2], reason: 'Mathematics was unticked');
  });

  test('changing the language in Settings saves it to the profile', () async {
    SharedPreferences.setMockInitialValues({});
    final languages = LanguageCubit(LanguagePreferences(await SharedPreferences.getInstance()));
    final session = SessionCubit(repository: FakeAuthRepository(), tokenStore: InMemoryTokenStore());
    await session.startSession(const AuthSession(tokens: tokensA, user: studentUser));
    final account = FakeAccountRepository(user: studentUser);
    final sync = LanguageSync(languages: languages, session: session, account: account)..start();

    await languages.select(AppLanguage.arabic);
    await Future<void>.delayed(Duration.zero);

    expect(account.profileUpdates.single.preferredLanguage, 'ar');
    expect(session.state.user!.preferredLanguage, 'ar');
    await sync.stop();
  });
}
