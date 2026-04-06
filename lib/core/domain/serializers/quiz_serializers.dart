import 'package:quiz_3_0_app/core/domain/models/quiz_result.dart';
import 'package:quiz_3_0_app/core/domain/models/quiz_session.dart';

class QuizSerializers {
  static QuizSessionModel sessionFromMap(Map<String, dynamic> map) {
    final levelId = (map['levelId'] as String?) ?? '';
    final answersRaw = (map['answers'] is List)
        ? List<dynamic>.from(map['answers'] as List)
        : const <dynamic>[];
    final answers = answersRaw
        .map((e) => (e is num) ? e.toInt() : -1)
        .where((e) => e >= 0)
        .toList(growable: false);
    final finished = (map['finished'] as bool?) ?? false;
    return QuizSessionModel(levelId: levelId, answers: answers, finished: finished);
  }

  static Map<String, dynamic> sessionToMap(QuizSessionModel s) => <String, dynamic>{
        'levelId': s.levelId,
        'answers': s.answers,
        'finished': s.finished,
      };

  static QuizResultModel resultFromMap(Map<String, dynamic> map) {
    return QuizResultModel(
      stars: ((map['stars'] as num?)?.toInt() ?? 0),
      correct: ((map['correct'] as num?)?.toInt() ?? 0),
      timeMs: ((map['timeMs'] as num?)?.toInt() ?? 0),
    );
  }

  static Map<String, dynamic> resultToMap(QuizResultModel r) => <String, dynamic>{
        'stars': r.stars,
        'correct': r.correct,
        'timeMs': r.timeMs,
      };
}

