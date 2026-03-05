import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/core/utils/energy_utils.dart';

class ProfileRepository {
  ProfileRepository._();
  static final ProfileRepository instance = ProfileRepository._();

  Future<SharedPreferences> get _prefs async => SharedPreferences.getInstance();

  Future<Map<String, dynamic>> loadSnapshot() async {
    final prefs = await _prefs;
    final raw = prefs.getString(StorageKeys.profileSnapshotJson);

    if (raw == null || raw.trim().isEmpty) {
      final created = _defaultSnapshot();
      await saveSnapshot(created);
      return created;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['profileSnapshot'] is Map) {
        return Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
      }
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}

    final fallback = _defaultSnapshot();
    await saveSnapshot(fallback);
    return fallback;
  }

  Future<void> saveSnapshot(Map<String, dynamic> snapshot) async {
    final prefs = await _prefs;
    await prefs.setString(
      StorageKeys.profileSnapshotJson,
      jsonEncode({'profileSnapshot': snapshot}),
    );
  }

  Future<Map<String, dynamic>> recomputeEnergyNow() async {
    final snapshot = await loadSnapshot();
    final energyRaw = (snapshot['energy'] is Map)
        ? Map<String, dynamic>.from(snapshot['energy'] as Map)
        : <String, dynamic>{};
    final now = DateTime.now().millisecondsSinceEpoch;
    final nextEnergy = EnergyUtils.recompute(energyRaw, now);
    snapshot['energy'] = nextEnergy;
    await saveSnapshot(snapshot);
    return nextEnergy;
  }

  Map<String, dynamic> _defaultSnapshot() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return <String, dynamic>{
      'schemaVersion': GameConfig.localSchemaVersion,
      'character': <String, dynamic>{},
      'economy': {'gold': 0, 'gems': 0},
      'energy': {
        'current': GameConfig.maxEnergy,
        'max': GameConfig.maxEnergy,
        'regenRateSec': GameConfig.energyRegenRateSec,
        'lastUpdateAt': now,
      },
      'progress': {'cities': <String, dynamic>{}},
      'roleProgress': <String, dynamic>{},
      'achievements': <String, dynamic>{},
      'stats': <String, dynamic>{},
      'daily': <String, dynamic>{},
    };
  }
}
