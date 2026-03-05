import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';

class LocalProfileMigrations {
  LocalProfileMigrations._();
  static const List<String> _roleIds = <String>[
    'explorer',
    'scientist',
    'adventurer',
    'time_traveler',
  ];

  static Future<void> run() async {
    final prefs = await SharedPreferences.getInstance();
    await _migrateProfileSnapshot(prefs);
    await _migrateLegacyCountryProgress(prefs);
  }

  static Future<void> _migrateProfileSnapshot(SharedPreferences prefs) async {
    final raw = prefs.getString(StorageKeys.profileSnapshotJson);
    if (raw == null || raw.trim().isEmpty) return;

    Map<String, dynamic> root;
    Map<String, dynamic> snap;
    bool wrapped = false;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['profileSnapshot'] is Map) {
        wrapped = true;
        root = Map<String, dynamic>.from(decoded);
        snap = Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
      } else if (decoded is Map) {
        root = <String, dynamic>{};
        snap = Map<String, dynamic>.from(decoded);
      } else {
        return;
      }
    } catch (_) {
      return;
    }

    bool changed = false;
    final schemaVersion = (snap['schemaVersion'] as num?)?.toInt() ?? 1;
    if (schemaVersion < GameConfig.localSchemaVersion) {
      changed = true;

      final progress = (snap['progress'] is Map)
          ? Map<String, dynamic>.from(snap['progress'] as Map)
          : <String, dynamic>{};
      final cities = (progress['cities'] is Map)
          ? Map<String, dynamic>.from(progress['cities'] as Map)
          : <String, dynamic>{};

      final cityKeys = cities.keys.toList();
      for (final cityId in cityKeys) {
        final city = (cities[cityId] is Map)
            ? Map<String, dynamic>.from(cities[cityId] as Map)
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
        cities[cityId] = city;
      }

      progress['cities'] = cities;
      snap['progress'] = progress;
      snap['schemaVersion'] = GameConfig.localSchemaVersion;
    }

    final roleProgressChanged = _ensureRoleProgress(snap);
    changed = changed || roleProgressChanged;

    if (!changed) {
      final sideRaw = prefs.getString(StorageKeys.roleProgressJson);
      if (sideRaw == null || sideRaw.trim().isEmpty) {
        await prefs.setString(
          StorageKeys.roleProgressJson,
          jsonEncode(snap['roleProgress']),
        );
      }
      return;
    }

    if (wrapped) {
      root['profileSnapshot'] = snap;
      await prefs.setString(StorageKeys.profileSnapshotJson, jsonEncode(root));
    } else {
      await prefs.setString(
        StorageKeys.profileSnapshotJson,
        jsonEncode({'profileSnapshot': snap}),
      );
    }
    await prefs.setString(
      StorageKeys.roleProgressJson,
      jsonEncode(snap['roleProgress']),
    );
  }

  static Future<void> _migrateLegacyCountryProgress(
      SharedPreferences prefs) async {
    final keys =
        prefs.getKeys().where((k) => k.startsWith('progress.')).toList();

    for (final key in keys) {
      final raw = prefs.getString(key);
      if (raw == null || raw.trim().isEmpty) continue;

      Map<String, dynamic> obj;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) continue;
        obj = Map<String, dynamic>.from(decoded);
      } catch (_) {
        continue;
      }

      final cities = (obj['cities'] is Map)
          ? Map<String, dynamic>.from(obj['cities'] as Map)
          : <String, dynamic>{};

      // Ensure at least city_1..city_5
      for (int c = 1; c <= GameConfig.citiesPerCountry; c++) {
        cities.putIfAbsent('city_$c', () => <String, dynamic>{});
      }

      for (int c = 1; c <= GameConfig.citiesPerCountry; c++) {
        final cityId = 'city_$c';
        final city = (cities[cityId] is Map)
            ? Map<String, dynamic>.from(cities[cityId] as Map)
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
        city['isUnlocked'] = _computeCityUnlock(cities, c);
        city['completionPct'] = GameConfig.completionPctFromStars(
          earnedStars: sumStars,
          levelsPerCity: GameConfig.levelsPerCity,
        );
        cities[cityId] = city;
      }

      obj['cities'] = cities;
      await prefs.setString(key, jsonEncode(obj));
    }
  }

  static bool _computeCityUnlock(Map<String, dynamic> cities, int cityIndex) {
    if (cityIndex == 1) return true;
    final prev = cities['city_${cityIndex - 1}'];
    if (prev is! Map) return false;
    final levels = prev['levels'];
    if (levels is! Map) return false;

    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      final node = levels['$i'];
      final stars =
          (node is Map) ? ((node['bestStars'] as num?)?.toInt() ?? 0) : 0;
      if (stars < 1) return false;
    }
    return true;
  }

  static Map<String, dynamic> _defaultLevelNode() => <String, dynamic>{
        'bestStars': 0,
        'bestCorrect': 0,
        'bestTimeMs': null,
        'plays': 0,
      };

  static bool _ensureRoleProgress(Map<String, dynamic> snap) {
    final roleProgress = (snap['roleProgress'] is Map)
        ? Map<String, dynamic>.from(snap['roleProgress'] as Map)
        : <String, dynamic>{};
    final roles = (roleProgress['roles'] is Map)
        ? Map<String, dynamic>.from(roleProgress['roles'] as Map)
        : <String, dynamic>{};

    bool changed = false;
    for (final roleId in _roleIds) {
      if (roles[roleId] is Map) continue;
      roles[roleId] = <String, dynamic>{
        'roleLevel': 1,
        'skillPoints': 0,
        'paths': <String, dynamic>{
          'A': <String, dynamic>{},
          'B': <String, dynamic>{},
          'C': <String, dynamic>{},
        },
      };
      changed = true;
    }

    var activeRoleId = roleProgress['activeRoleId'] as String?;
    if (activeRoleId == null || !roles.containsKey(activeRoleId)) {
      final character = (snap['character'] is Map)
          ? Map<String, dynamic>.from(snap['character'] as Map)
          : <String, dynamic>{};
      final fromCharacter = character['roleId'] as String?;
      activeRoleId =
          roles.containsKey(fromCharacter) ? fromCharacter : _roleIds.first;
      changed = true;
    }

    if (!changed) return false;
    roleProgress['activeRoleId'] = activeRoleId;
    roleProgress['roles'] = roles;
    snap['roleProgress'] = roleProgress;
    return true;
  }
}
