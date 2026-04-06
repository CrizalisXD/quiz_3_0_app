class QuizSessionModel {
  final String levelId; // e.g., city_1:level_3
  final List<int> answers; // compact encoding of answers indices
  final bool finished;

  const QuizSessionModel({
    required this.levelId,
    required this.answers,
    required this.finished,
  });
}

