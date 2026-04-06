import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:quiz_3_0_app/core/testing/app_test_keys.dart';
import 'package:quiz_3_0_app/main.dart' as app;

import 'test_utils.dart';

Future<void> _playQuizAndOpenResults(WidgetTester tester) async {
  e2eTestLog('route_enter', screen: 'app_launch');
  app.main();
  await tester.pump();

  await waitForScreenReady(tester, AppTestKeys.loginReady, screen: 'login');
  final first = await tapUntilAnyVisible(
    tester,
    AppTestKeys.loginGuestButton,
    [AppTestKeys.createCharacterReady, AppTestKeys.homeReady],
    screenReadyKey: AppTestKeys.loginReady,
    screen: 'login',
    attempts: 8,
    waitAfterEachTap: const Duration(seconds: 5),
  );
  if (first == AppTestKeys.createCharacterReady) {
    await enterTextWhenReady(
      tester,
      AppTestKeys.createCharacterNameField,
      'SmokeE2E',
      screenReadyKey: AppTestKeys.createCharacterReady,
      screen: 'create_character',
    );
    await tapWhenReady(tester, '${AppTestKeys.createCharacterRolePrefix}explorer',
        screenReadyKey: AppTestKeys.createCharacterReady, screen: 'create_character');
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
  // Single, explicit tap on level 1 card by key; then wait for quiz to be ready.
  await tapWhenReady(
    tester,
    '${AppTestKeys.levelCardPrefix}1',
    screenReadyKey: AppTestKeys.levelReady,
    screen: 'level',
  );
  await waitForScreenReady(tester, AppTestKeys.quizReady, screen: 'quiz');

  await waitForScreenReady(tester, AppTestKeys.quizReady, screen: 'quiz');
  for (int i = 0; i < 10; i++) {
    await tapWhenReady(
      tester,
      '${AppTestKeys.quizAnswerPrefix}0',
      screenReadyKey: AppTestKeys.quizReady,
      screen: 'quiz',
    );
    await tapWhenReady(tester, AppTestKeys.quizNextButton, screen: 'quiz');
  }

  await waitForScreenReady(tester, AppTestKeys.resultsReady, screen: 'results');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('results → Home button returns to home', (tester) async {
    await _playQuizAndOpenResults(tester);
    await tapWhenReady(
      tester,
      AppTestKeys.quizResultsHomeButton,
      screenReadyKey: AppTestKeys.resultsReady,
      screen: 'results',
    );
    await waitForScreenReady(tester, AppTestKeys.homeReady, screen: 'home');
    expect(byKeyName(AppTestKeys.homeReady), findsOneWidget);
  });

  testWidgets('results → Retry button starts the same level again', (tester) async {
    await _playQuizAndOpenResults(tester);
    await tapWhenReady(
      tester,
      AppTestKeys.quizResultsRetryButton,
      screenReadyKey: AppTestKeys.resultsReady,
      screen: 'results',
    );
    await waitForScreenReady(tester, AppTestKeys.quizReady, screen: 'quiz');
    expect(byKeyName(AppTestKeys.quizReady), findsOneWidget);
  });

  testWidgets('results → Next button starts next level (or exits if last)', (tester) async {
    await _playQuizAndOpenResults(tester);
    await tapWhenReady(
      tester,
      AppTestKeys.quizResultsNextButton,
      screenReadyKey: AppTestKeys.resultsReady,
      screen: 'results',
    );
    // For non-final level this should start next quiz; otherwise pop back.
    final key = await waitForAnyKey(
      tester,
      [AppTestKeys.quizReady, AppTestKeys.levelReady, AppTestKeys.cityReady],
    );
    expect([AppTestKeys.quizReady, AppTestKeys.levelReady, AppTestKeys.cityReady], contains(key));
  });
}
