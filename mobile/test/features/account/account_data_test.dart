import 'dart:convert';

import 'package:etutor_app/core/api/api_failure.dart';
import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/core/auth/token_store.dart';
import 'package:etutor_app/features/account/controllers/account_cubits.dart';
import 'package:etutor_app/features/account/views/account_data_screen.dart';
import 'package:etutor_app/features/auth/controllers/session_cubit.dart';
import 'package:etutor_app/features/auth/models/app_user.dart';
import 'package:etutor_app/features/auth/models/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_account_repository.dart';
import '../../helpers/fake_assignment_repositories.dart';
import '../../helpers/fake_auth_repository.dart';
import '../../helpers/pump_screen.dart';

const _minor = AppUser(
  id: 'u-1',
  email: 'lina@etutor.test',
  role: UserRole.student,
  displayName: 'Lina',
  preferredLanguage: 'en',
  timeZoneId: 'Asia/Amman',
  countryCode: 'JO',
  guardianConsent: GuardianConsent.pending,
  guardianEmail: 'mother@example.com',
);

Future<(SessionCubit, FakeAccountRepository, FakeFileGateway)> _pump(WidgetTester tester, AppUser user) async {
  tester.view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final session = SessionCubit(repository: FakeAuthRepository(), tokenStore: InMemoryTokenStore());
  await session.startSession(AuthSession(tokens: tokensA, user: user));
  final account = FakeAccountRepository(user: user);
  final files = FakeFileGateway();
  await pumpScreen(
    tester,
    BlocProvider.value(
      value: session,
      child: AccountDataScreen(
        createController: () => AccountDataCubit(repository: account, session: session),
        files: files,
      ),
    ),
  );
  return (session, account, files);
}

void main() {
  testWidgets('downloading the data saves a JSON file where the user chooses', (tester) async {
    final (_, _, files) = await _pump(tester, studentUser);

    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();

    final (name, bytes) = files.saved.single;
    expect(name, 'etutor-my-data.json');
    expect(jsonDecode(utf8.decode(bytes)), {
      'profile': {'email': 'lina@etutor.test'},
    });
  });

  testWidgets('deleting asks for the password, then signs out', (tester) async {
    final (session, account, _) = await _pump(tester, studentUser);

    await tester.tap(find.text('Delete account').first);
    await tester.pumpAndSettle();
    expect(find.text("This can't be undone. Enter your password to confirm."), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Correct-horse-42');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await tester.pumpAndSettle();

    expect(account.deletePasswords, ['Correct-horse-42']);
    expect(session.state.status, SessionStatus.signedOut);
  });

  testWidgets('a wrong password keeps the account', (tester) async {
    final (session, account, _) = await _pump(tester, studentUser);
    account.deleteResult = const ApiError(
      ApiFailure(
        kind: ApiFailureKind.validation,
        code: 'auth.invalid_credentials',
        statusCode: 400,
        errors: [ApiFieldError(code: 'auth.invalid_credentials', message: 'wrong', field: 'password')],
      ),
    );

    await tester.tap(find.text('Delete account').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'nope');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await tester.pumpAndSettle();

    expect(session.state.status, SessionStatus.signedIn);
  });

  testWidgets('an under-18 student can send the guardian email again, to a new address', (tester) async {
    final (_, account, _) = await _pump(tester, _minor);
    expect(find.text('Waiting'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'mother@example.com'), 'father@example.com');
    await tester.tap(find.text('Send the email again'));
    await tester.pumpAndSettle();

    expect(account.consentEmails, ['father@example.com']);
    expect(find.text('Sent. Ask them to check their inbox.'), findsOneWidget);
  });
}
