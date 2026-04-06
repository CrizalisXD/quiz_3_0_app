import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/domain/models/city_progress.dart';
import 'package:quiz_3_0_app/core/domain/serializers/progress_serializers.dart';

void main() {
  group('ProgressSerializers.cityFromMap/cityToMap', () {
    test('normalizes missing fields, clamps stars, computes completion', () {
      final raw = <String, dynamic>{
        'levels': {
          '1': {'bestStars': 5, 'bestCorrect': 7, 'bestTimeMs': 120000, 'plays': 3},
          // level 2 missing -> should be defaulted
        },
        // isUnlocked missing -> depends on cityIndex
      };

      final city = ProgressSerializers.cityFromMap(raw, cityIndex: 1);
      expect(city.isUnlocked, true);
      expect(city.levels.length, GameConfig.levelsPerCity);
      expect(city.levels[1]!.bestStars, 3); // clamped to maxStarsPerLevel
      expect(city.levels[2]!.bestStars, 0);

      // Completion should be computed from stars
      final out = ProgressSerializers.cityToMap(city);
      expect(out['levels']['1']['bestStars'], 3);
      expect(out['levels']['2']['bestStars'], 0);
      expect(out['completionPct'], isA<int>());
    });

    test('respects explicit isUnlocked for non-first city', () {
      final raw = <String, dynamic>{
        'isUnlocked': true,
        'levels': {
          for (int i = 1; i <= GameConfig.levelsPerCity; i++)
            '$i': {'bestStars': 0, 'bestCorrect': 0, 'bestTimeMs': null, 'plays': 0}
        }
      };
      final city = ProgressSerializers.cityFromMap(raw, cityIndex: 3);
      expect(city.isUnlocked, true);

      final lockedRaw = <String, dynamic>{'levels': {}};
      final locked = ProgressSerializers.cityFromMap(lockedRaw, cityIndex: 3);
      expect(locked.isUnlocked, false);
    });
  });
}

