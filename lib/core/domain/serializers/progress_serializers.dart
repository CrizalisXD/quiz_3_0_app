import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/domain/models/city_progress.dart';
import 'package:quiz_3_0_app/core/domain/models/level_result_node.dart';

class ProgressSerializers {
  static CityProgress cityFromMap(Map<String, dynamic> map, {required int cityIndex}) {
    final levelsRaw = (map['levels'] is Map)
        ? Map<String, dynamic>.from(map['levels'] as Map)
        : <String, dynamic>{};
    final levels = <int, LevelResultNode>{};
    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      final node = levelsRaw['$i'];
      if (node is Map) {
        levels[i] = LevelResultNode(
          bestStars: ((node['bestStars'] as num?)?.toInt() ?? 0)
              .clamp(0, GameConfig.maxStarsPerLevel),
          bestCorrect: ((node['bestCorrect'] as num?)?.toInt() ?? 0),
          bestTimeMs: (node['bestTimeMs'] as num?)?.toInt(),
          plays: ((node['plays'] as num?)?.toInt() ?? 0),
        );
      } else {
        levels[i] = const LevelResultNode(
          bestStars: 0,
          bestCorrect: 0,
          bestTimeMs: null,
          plays: 0,
        );
      }
    }

    int sumStars = 0;
    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      sumStars += levels[i]!.bestStars;
    }

    final completion = GameConfig.completionPctFromStars(
      earnedStars: sumStars,
      levelsPerCity: GameConfig.levelsPerCity,
    );

    final unlocked = (map['isUnlocked'] is bool)
        ? map['isUnlocked'] as bool
        : (cityIndex == 1);

    return CityProgress(
      isUnlocked: unlocked,
      levels: levels,
      completionPct: completion,
    );
  }

  static Map<String, dynamic> cityToMap(CityProgress city) {
    return <String, dynamic>{
      'isUnlocked': city.isUnlocked,
      'levels': {
        for (int i = 1; i <= GameConfig.levelsPerCity; i++)
          '$i': {
            'bestStars': city.levels[i]?.bestStars ?? 0,
            'bestCorrect': city.levels[i]?.bestCorrect ?? 0,
            'bestTimeMs': city.levels[i]?.bestTimeMs,
            'plays': city.levels[i]?.plays ?? 0,
          },
      },
      'completionPct': city.completionPct,
    };
  }
}

