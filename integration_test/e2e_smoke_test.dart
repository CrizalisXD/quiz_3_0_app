import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:quiz_3_0_app/core/testing/app_test_keys.dart';
import 'package:quiz_3_0_app/main.dart' as app;

import 'test_utils.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'canonical mobile smoke: guest -> create -> quiz -> results -> home',
      (tester) async {
    e2eTestLog('route_enter', screen: 'app_launch');
    app.main();
    await tester.pump();

    await waitForScreenReady(tester, AppTestKeys.loginReady, screen: 'login');
    final firstScreenAfterGuest = await tapUntilAnyVisible(
      tester,
      AppTestKeys.loginGuestButton,
      [AppTestKeys.createCharacterReady, AppTestKeys.homeReady],
      screenReadyKey: AppTestKeys.loginReady,
      screen: 'login',
      attempts: 8,
      waitAfterEachTap: const Duration(seconds: 5),
    );
    if (firstScreenAfterGuest == AppTestKeys.createCharacterReady) {
      await enterTextWhenReady(
        tester,
        AppTestKeys.createCharacterNameField,
        'SmokeE2E',
        screenReadyKey: AppTestKeys.createCharacterReady,
        screen: 'create_character',
      );
      await tapWhenReady(
        tester,
        '${AppTestKeys.createCharacterRolePrefix}explorer',
        screenReadyKey: AppTestKeys.createCharacterReady,
        screen: 'create_character',
      );
      await tapWhenReady(
        tester,
        '${AppTestKeys.createCharacterAvatarPrefix}explorer_01',
        screenReadyKey: AppTestKeys.createCharacterReady,
        screen: 'create_character',
      );
      await tapWhenReady(
        tester,
        AppTestKeys.createCharacterSubmitButton,
        screenReadyKey: AppTestKeys.createCharacterReady,
        screen: 'create_character',
      );
    }

    await waitForScreenReady(tester, AppTestKeys.homeReady, screen: 'home');
    await tapWhenReady(
      tester,
      '${AppTestKeys.homeCountryCardPrefix}japan',
      screenReadyKey: AppTestKeys.homeReady,
      screen: 'home',
    );

    await waitForScreenReady(tester, AppTestKeys.cityReady, screen: 'city');
    await tapWhenReady(
      tester,
      '${AppTestKeys.cityCardPrefix}japan_tokyo_1',
      screenReadyKey: AppTestKeys.cityReady,
      screen: 'city',
    );

    await waitForScreenReady(tester, AppTestKeys.levelReady, screen: 'level');
    // Single, explicit tap on level 1 card, then wait for quiz to be ready.
    await tapWhenReady(
      tester,
      '${AppTestKeys.levelCardPrefix}1',
      screenReadyKey: AppTestKeys.levelReady,
      screen: 'level',
    );
    await waitForScreenReady(tester, AppTestKeys.quizReady, screen: 'quiz');

    // Wait until quiz finished its async init
    await waitForScreenReady(tester, AppTestKeys.quizReady, screen: 'quiz');
    for (int i = 0; i < 10; i++) {
      await tapWhenReady(
        tester,
        '${AppTestKeys.quizAnswerPrefix}0',
        screenReadyKey: AppTestKeys.quizReady,
        screen: 'quiz',
      );
      await tapWhenReady(
        tester,
        AppTestKeys.quizNextButton,
        screen: 'quiz',
      );
    }

    await waitForScreenReady(
      tester,
      AppTestKeys.resultsReady,
      screen: 'results',
    );
    await tapWhenReady(
      tester,
      AppTestKeys.quizResultsHomeButton,
      screenReadyKey: AppTestKeys.resultsReady,
      screen: 'results',
    );

    await waitForScreenReady(tester, AppTestKeys.homeReady, screen: 'home');
    expect(byKeyName(AppTestKeys.homeReady), findsOneWidget);
  });
}
