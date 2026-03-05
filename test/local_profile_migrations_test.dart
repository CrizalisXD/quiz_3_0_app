import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/migrations/local_profile_migrations.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('migrates profile snapshot from 5 levels to 10 levels', () async {
    SharedPreferences.setMockInitialValues({
      StorageKeys.profileSnapshotJson: jsonEncode({
        'profileSnapshot': {
          'schemaVersion': 1,
          'progress': {
            'cities': {
              'city_1': {
                'isUnlocked': true,
                'levels': {
                  for (int i = 1; i <= 5; i++)
                    '$i': {
                      'bestStars': i == 1 ? 3 : 0,
                      'bestCorrect': 0,
                      'bestTimeMs': null,
                      'plays': 0,
                    },
                },
              },
            },
          },
        },
      }),
    });

    await LocalProfileMigrations.run();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(StorageKeys.profileSnapshotJson);
    expect(raw, isNotNull);

    final root = jsonDecode(raw!) as Map<String, dynamic>;
    final snap = Map<String, dynamic>.from(root['profileSnapshot'] as Map);
    expect(snap['schemaVersion'], GameConfig.localSchemaVersion);

    final progress = Map<String, dynamic>.from(snap['progress'] as Map);
    final cities = Map<String, dynamic>.from(progress['cities'] as Map);
    final city1 = Map<String, dynamic>.from(cities['city_1'] as Map);
    final levels = Map<String, dynamic>.from(city1['levels'] as Map);
    expect(levels.length, GameConfig.levelsPerCity);
    expect(levels['10'], isA<Map>());
    expect(city1['completionPct'], 10); // 3 / 30 => 10%
  });

  test('migrates legacy progress country keys and city unlock rules', () async {
    SharedPreferences.setMockInitialValues({
      'progress.japan': jsonEncode({
        'cities': {
          'city_1': {
            'levels': {
              for (int i = 1; i <= 5; i++)
                '$i': {
                  'bestStars': 1,
                  'bestCorrect': 0,
                  'bestTimeMs': null,
                  'plays': 0,
                },
            },
          },
        },
      }),
    });

    await LocalProfileMigrations.run();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('progress.japan');
    expect(raw, isNotNull);

    final data = Map<String, dynamic>.from(jsonDecode(raw!) as Map);
    final cities = Map<String, dynamic>.from(data['cities'] as Map);
    expect(cities.length, GameConfig.citiesPerCountry);

    final city1 = Map<String, dynamic>.from(cities['city_1'] as Map);
    final city2 = Map<String, dynamic>.from(cities['city_2'] as Map);
    final levels1 = Map<String, dynamic>.from(city1['levels'] as Map);
    expect(levels1.length, GameConfig.levelsPerCity);
    expect(city1['isUnlocked'], isTrue);
    expect(city2['isUnlocked'], isFalse); // because levels 6..10 are 0*
  });
}
