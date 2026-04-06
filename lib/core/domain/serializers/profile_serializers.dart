import 'package:quiz_3_0_app/core/domain/models/energy_state.dart';
import 'package:quiz_3_0_app/core/domain/models/profile_snapshot.dart';

class ProfileSerializers {
  static ProfileSnapshotModel fromMap(Map<String, dynamic> raw) {
    final schema = (raw['schemaVersion'] as num?)?.toInt() ?? 1;
    final energyRaw = (raw['energy'] is Map)
        ? Map<String, dynamic>.from(raw['energy'] as Map)
        : <String, dynamic>{};
    final energy = EnergyState(
      current: ((energyRaw['current'] as num?)?.toInt() ?? 10),
      max: ((energyRaw['max'] as num?)?.toInt() ?? 10),
      regenRateSec: ((energyRaw['regenRateSec'] as num?)?.toInt() ?? 1200),
      lastUpdateAtMs: ((energyRaw['lastUpdateAt'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch),
    );
    return ProfileSnapshotModel(
      schemaVersion: schema,
      character: (raw['character'] is Map)
          ? Map<String, dynamic>.from(raw['character'] as Map)
          : <String, dynamic>{},
      economy: (raw['economy'] is Map)
          ? Map<String, dynamic>.from(raw['economy'] as Map)
          : <String, dynamic>{'gold': 0, 'gems': 0},
      energy: energy,
      progress: (raw['progress'] is Map)
          ? Map<String, dynamic>.from(raw['progress'] as Map)
          : <String, dynamic>{'cities': <String, dynamic>{}},
      roleProgress: (raw['roleProgress'] is Map)
          ? Map<String, dynamic>.from(raw['roleProgress'] as Map)
          : <String, dynamic>{},
      achievements: (raw['achievements'] is Map)
          ? Map<String, dynamic>.from(raw['achievements'] as Map)
          : <String, dynamic>{},
    );
  }

  static Map<String, dynamic> toMap(ProfileSnapshotModel snap) {
    return <String, dynamic>{
      'schemaVersion': snap.schemaVersion,
      'character': snap.character,
      'economy': snap.economy,
      'energy': {
        'current': snap.energy.current,
        'max': snap.energy.max,
        'regenRateSec': snap.energy.regenRateSec,
        'lastUpdateAt': snap.energy.lastUpdateAtMs,
      },
      'progress': snap.progress,
      'roleProgress': snap.roleProgress,
      'achievements': snap.achievements,
    };
  }
}

