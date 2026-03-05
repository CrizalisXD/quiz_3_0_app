class GameConfig {
  GameConfig._();

  static const int countriesPerGame = 5;
  static const int citiesPerCountry = 5;

  static const int levelsPerCity = 10;
  static const int questionsPerLevel = 10;
  static const int timePerQuestionSec = 20;

  static const int maxStarsPerLevel = 3;

  static const int maxEnergy = 10;
  static const int energyCostPerLevel = 1;
  static const int energyRegenRateSec = 1200;

  static const int localSchemaVersion = 4;

  static int maxStarsPerCity({int levelsPerCity = GameConfig.levelsPerCity}) =>
      levelsPerCity * maxStarsPerLevel;

  static int completionPctFromStars({
    required int earnedStars,
    required int levelsPerCity,
  }) {
    final maxStars = maxStarsPerCity(levelsPerCity: levelsPerCity);
    if (maxStars <= 0) return 0;
    final clampedEarned = earnedStars.clamp(0, maxStars);
    if (clampedEarned == maxStars) return 100;
    return ((clampedEarned / maxStars) * 100.0).floor().clamp(0, 99);
  }
}
