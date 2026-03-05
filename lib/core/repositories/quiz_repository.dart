import 'package:quiz_3_0_app/core/quiz/quiz_session_store.dart';

class QuizRepository {
  QuizRepository._();
  static final QuizRepository instance = QuizRepository._();

  Future<void> startSession(Map<String, dynamic> sessionJson) {
    return QuizSessionStore.instance.saveActiveSession(sessionJson);
  }

  Future<void> persistAnswers({
    required String sessionId,
    required List<Map<String, dynamic>> answersLog,
  }) {
    return QuizSessionStore.instance.saveAnswersLog(
      sessionId: sessionId,
      answersLog: answersLog,
    );
  }

  Future<bool> isSessionFinished(String sessionId) {
    return QuizSessionStore.instance.isFinished(sessionId);
  }

  Future<void> finishSession({
    required String sessionId,
    required Map<String, dynamic> result,
  }) {
    return QuizSessionStore.instance.markFinished(
      sessionId: sessionId,
      result: result,
    );
  }

  Future<void> clearActiveSession() => QuizSessionStore.instance.clearActiveSession();
}
