import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/config/game_config.dart';

class ProgressRepository {
  ProgressRepository._();
  static final ProgressRepository instance = ProgressRepository._();

  Future<SharedPreferences> get _prefs async => SharedPreferences.getInstance();

  String keyForCountry(String countryId) => 'progress.$countryId';

  Future<Map<String, dynamic>> loadCountryProgress(String countryId) async {
    final prefs = await _prefs;
    final raw = prefs.getString(keyForCountry(countryId));
    if (raw == null || raw.trim().isEmpty) return _defaultCountryProgress();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final data = Map<String, dynamic>.from(decoded);
        return _normalizeCountryProgress(data);
      }
    } catch (_) {}
    return _defaultCountryProgress();
  }

  Future<void> saveCountryProgress(String countryId, Map<String, dynamic> progress) async {
    final prefs = await _prefs;
    await prefs.setString(keyForCountry(countryId), jsonEncode(_normalizeCountryProgress(progress)));
  }

  Map<String, dynamic> _normalizeCountryProgress(Map<String, dynamic> data) {
    final cities = (data['cities'] is Map)
        ? Map<String, dynamic>.from(data['cities'] as Map)
        : <String, dynamic>{};

    for (int cityIndex = 1; cityIndex <= GameConfig.citiesPerCountry; cityIndex++) {
      final cityKey = 'city_$cityIndex';
      final city = (cities[cityKey] is Map)
          ? Map<String, dynamic>.from(cities[cityKey] as Map)
          : <String, dynamic>{};
      final levels = (city['levels'] is Map)
          ? Map<String, dynamic>.from(city['levels'] as Map)
          : <String, dynamic>{};

      for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
        levels.putIfAbsent('$i', () => _defaultLevelNode());
      }

      int sumStars = 0;
      for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
        final node = levels['$i'];
        if (node is Map) {
          sumStars += ((node['bestStars'] as num?)?.toInt() ?? 0)
              .clamp(0, GameConfig.maxStarsPerLevel);
        }
      }

      city['levels'] = levels;
      city['completionPct'] = GameConfig.completionPctFromStars(
        earnedStars: sumStars,
        levelsPerCity: GameConfig.levelsPerCity,
      );
      city['isUnlocked'] = cityIndex == 1 ? true : _isCityUnlocked(cities, cityIndex);
      cities[cityKey] = city;
    }

    data['cities'] = cities;
    return data;
  }

  bool _isCityUnlocked(Map<String, dynamic> cities, int cityIndex) {
    if (cityIndex == 1) return true;
    final prev = cities['city_${cityIndex - 1}'];
    if (prev is! Map) return false;
    final levels = prev['levels'];
    if (levels is! Map) return false;

    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      final node = levels['$i'];
      final stars = (node is Map) ? ((node['bestStars'] as num?)?.toInt() ?? 0) : 0;
      if (stars < 1) return false;
    }
    return true;
  }

  Map<String, dynamic> _defaultCountryProgress() {
    final cities = <String, dynamic>{};
    for (int cityIndex = 1; cityIndex <= GameConfig.citiesPerCountry; cityIndex++) {
      cities['city_$cityIndex'] = <String, dynamic>{
        'isUnlocked': cityIndex == 1,
        'levels': {
          for (int i = 1; i <= GameConfig.levelsPerCity; i++) '$i': _defaultLevelNode(),
        },
        'completionPct': 0,
      };
    }
    return <String, dynamic>{'cities': cities};
  }

  Map<String, dynamic> _defaultLevelNode() => <String, dynamic>{
        'bestStars': 0,
        'bestCorrect': 0,
        'bestTimeMs': null,
        'plays': 0,
      };
}
