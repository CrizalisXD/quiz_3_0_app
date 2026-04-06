import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/domain/models/city_progress.dart';
import 'package:quiz_3_0_app/core/domain/models/level_result_node.dart';

class Invariants {
  static bool isValidCity(CityProgress c) {
    if (c.levels.length != GameConfig.levelsPerCity) return false;
    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      final LevelResultNode? n = c.levels[i];
      if (n == null) return false;
      if (n.bestStars < 0 || n.bestStars > GameConfig.maxStarsPerLevel) return false;
      if (n.bestCorrect < 0) return false;
      if (n.plays < 0) return false;
    }
    if (c.completionPct < 0 || c.completionPct > 100) return false;
    return true;
  }
}

