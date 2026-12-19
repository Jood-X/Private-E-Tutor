import 'package:etutor_app/core/api/api_result.dart';
import 'package:etutor_app/features/auth/models/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_auth_repository.dart';
import '../helpers/test_app.dart';

/// The web app on a computer screen (D43): side navigation, centred and width-limited content.
void _screen(WidgetTester tester, Size size) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('on a wide screen the tabs move to a side rail', (tester) async {
    _screen(tester, const Size(1280, 800));
    // English, so the rail is on the left (in Arabic it is on the right).
    final user = teacherUser.copyWith(preferredLanguage: 'en');
    final auth = FakeAuthRepository()..refreshResult = ApiSuccess(AuthSession(tokens: tokensB, user: user));
    await TestApp.pump(tester, auth: auth, savedTokens: tokensA);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    // The whole app is centred and at most 1100 px wide.
    expect(tester.getSize(find.byType(NavigationRail)).height, 800);
    expect(tester.getTopLeft(find.byType(NavigationRail)).dx, (1280 - 1100) / 2);
  });

  testWidgets('on a phone the tabs stay at the bottom', (tester) async {
    _screen(tester, const Size(400, 800));
    final auth =
        FakeAuthRepository()..refreshResult = const ApiSuccess(AuthSession(tokens: tokensB, user: teacherUser));
    await TestApp.pump(tester, auth: auth, savedTokens: tokensA);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('the welcome page stays a readable column on a wide screen', (tester) async {
    _screen(tester, const Size(1280, 800));
    await TestApp.pump(tester);

    final button = tester.getSize(find.widgetWithText(FilledButton, "I'm a student"));
    expect(button.width, lessThanOrEqualTo(640));
  });
}
