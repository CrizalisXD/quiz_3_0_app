import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/quiz/retry_question_policy.dart';

void main() {
  List<String> ids(int count, {String prefix = 'q'}) =>
      List<String>.generate(count, (i) => '$prefix${i + 1}');

  test('retry excludes all previous questions when pool allows', () {
    final previous = ids(10);
    final pool = [...previous, ...ids(10, prefix: 'n')];
    final selected = RetryQuestionPolicy.pick<String>(
      preferredPool: pool,
      fullPool: pool,
      blockedIds: previous.toSet(),
      questionCount: 10,
      minNewCount: 5,
      seed: 42,
      idOf: (x) => x,
    );

    expect(selected.selected.length, 10);
    expect(selected.selected.toSet().intersection(previous.toSet()), isEmpty);
    expect(selected.newCount, 10);
  });

  test('retry fallback keeps at least minNewCount when possible', () {
    final previous = ids(10);
    final pool = [...previous, ...ids(7, prefix: 'n')];
    final selected = RetryQuestionPolicy.pick<String>(
      preferredPool: pool,
      fullPool: pool,
      blockedIds: previous.toSet(),
      questionCount: 10,
      minNewCount: 5,
      seed: 7,
      idOf: (x) => x,
    );

    expect(selected.selected.length, 10);
    expect(selected.newCount, greaterThanOrEqualTo(5));
  });

  test('retry fallback uses all new questions if less than minNewCount available', () {
    final previous = ids(10);
    final pool = [...previous, ...ids(4, prefix: 'n')];
    final selected = RetryQuestionPolicy.pick<String>(
      preferredPool: pool,
      fullPool: pool,
      blockedIds: previous.toSet(),
      questionCount: 10,
      minNewCount: 5,
      seed: 99,
      idOf: (x) => x,
    );

    expect(selected.selected.length, 10);
    expect(selected.newCount, 4);
  });
}
