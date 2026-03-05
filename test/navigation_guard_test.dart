import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/app_state.dart';
import 'package:quiz_3_0_app/core/navigation/navigation_guard.dart';

void main() {
  group('NavigationGuard', () {
    test('idle allows regular routes', () {
      expect(NavigationGuard.canOpenRoute(AppState.idle, '/home'), isTrue);
      expect(NavigationGuard.canOpenRoute(AppState.idle, '/quiz'), isTrue);
      expect(NavigationGuard.canOpenRoute(AppState.idle, '/settings'), isTrue);
    });

    test('quizActive allows only quiz route', () {
      expect(NavigationGuard.canOpenRoute(AppState.quizActive, '/quiz'), isTrue);
      expect(NavigationGuard.canOpenRoute(AppState.quizActive, '/home'), isFalse);
      expect(NavigationGuard.canOpenRoute(AppState.quizActive, '/shop'), isFalse);
      expect(
        NavigationGuard.canOpenServiceOverlay(AppState.quizActive),
        isFalse,
      );
    });

    test('results blocks service and quiz, allows exit routes only', () {
      expect(NavigationGuard.canOpenRoute(AppState.results, '/home'), isTrue);
      expect(NavigationGuard.canOpenRoute(AppState.results, '/levels'), isTrue);
      expect(NavigationGuard.canOpenRoute(AppState.results, '/city'), isTrue);
      expect(NavigationGuard.canOpenRoute(AppState.results, '/quiz'), isFalse);
      expect(
        NavigationGuard.canOpenRoute(AppState.results, '/settings'),
        isFalse,
      );
      expect(
        NavigationGuard.canOpenServiceOverlay(AppState.results),
        isFalse,
      );
    });
  });
}
