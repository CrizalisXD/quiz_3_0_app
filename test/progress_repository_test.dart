import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/repositories/progress_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('default country progress has 5 cities and 10 levels each', () async {
    SharedPreferences.setMockInitialValues({});
    final repo = ProgressRepository.instance;

    final progress = await repo.loadCountryProgress('japan');
    final cities = Map<String, dynamic>.from(progress['cities'] as Map);
    expect(cities.length, GameConfig.citiesPerCountry);

    for (int c = 1; c <= GameConfig.citiesPerCountry; c++) {
      final city = Map<String, dynamic>.from(cities['city_$c'] as Map);
      final levels = Map<String, dynamic>.from(city['levels'] as Map);
      expect(levels.length, GameConfig.levelsPerCity);
    }
  });

  test('completionPctFromStars uses floor and strict 100 rule', () {
    expect(
      GameConfig.completionPctFromStars(earnedStars: 0, levelsPerCity: 10),
      0,
    );
    expect(
      GameConfig.completionPctFromStars(earnedStars: 10, levelsPerCity: 10),
      33,
    );
    expect(
      GameConfig.completionPctFromStars(earnedStars: 29, levelsPerCity: 10),
      96,
    );
    expect(
      GameConfig.completionPctFromStars(earnedStars: 30, levelsPerCity: 10),
      100,
    );
  });
}
