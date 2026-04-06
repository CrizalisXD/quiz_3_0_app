import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/domain/serializers/quiz_serializers.dart';

void main() {
  test('QuizSerializers session/result round-trip', () {
    final s = QuizSerializers.sessionFromMap({
      'levelId': 'city_1:level_2',
      'answers': [1, 0, 2],
      'finished': true,
    });
    final sm = QuizSerializers.sessionToMap(s);
    expect(sm['levelId'], 'city_1:level_2');
    expect((sm['answers'] as List).length, 3);
    expect(sm['finished'], true);

    final r = QuizSerializers.resultFromMap({
      'stars': 3,
      'correct': 10,
      'timeMs': 90000,
    });
    final rm = QuizSerializers.resultToMap(r);
    expect(rm['stars'], 3);
    expect(rm['correct'], 10);
    expect(rm['timeMs'], 90000);
  });
}

