import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/quiz/quiz_session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('marks session finished and clears active session', () async {
    SharedPreferences.setMockInitialValues({});
    final store = QuizSessionStore.instance;

    await store.saveActiveSession({
      'sessionId': 's1',
      'state': 'active',
      'questionIds': ['q1'],
    });

    expect(await store.readActiveSession(), isNotNull);

    await store.markFinished(
      sessionId: 's1',
      result: {'correctCount': 7},
    );

    expect(await store.isFinished('s1'), isTrue);
    expect(await store.readActiveSession(), isNull);
  });

  test('clearActiveSession drops unfinished session on relaunch policy', () async {
    SharedPreferences.setMockInitialValues({});
    final store = QuizSessionStore.instance;

    await store.saveActiveSession({
      'sessionId': 's2',
      'state': 'active',
      'questionIds': ['q1', 'q2'],
    });
    expect(await store.readActiveSession(), isNotNull);
    expect(await store.isFinished('s2'), isFalse);

    await store.clearActiveSession();
    expect(await store.readActiveSession(), isNull);
    expect(await store.isFinished('s2'), isFalse);
  });
}
