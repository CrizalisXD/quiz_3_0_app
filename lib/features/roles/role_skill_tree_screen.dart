import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quiz_3_0_app/core/widgets/kumo_app_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/app_state.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';

/// ------------------------------------------------------------
/// Character gate (Role skill tree screen.md): нельзя без персонажа
/// В проекте у вас уже есть текущий пользователь/персонаж.
/// Здесь — фасад, который нужно подменить на вашу реализацию.
/// ------------------------------------------------------------
abstract class CharacterFacade {
  bool get hasCharacter;
  String? get characterName;
  String
      get activeRoleIdFromCharacter; // роль, выбранная при создании/в профиле
}

final characterFacadeProvider =
    Provider<CharacterFacade>((ref) => _NoopCharacterFacade());

class _NoopCharacterFacade implements CharacterFacade {
  @override
  bool get hasCharacter => true; // поменяйте на false, чтобы увидеть заглушку

  @override
  String? get characterName => 'Player';

  @override
  String get activeRoleIdFromCharacter => 'explorer';
}

/// ------------------------------------------------------------
/// Skill tree definition (JSON дерево умений.md)
/// Assset path: assets/skill_tree/role_skill_tree.json
/// ------------------------------------------------------------
const String kSkillTreeAssetPath = 'assets/skill_tree/role_skill_tree.json';

class SkillTreeDef {
  final String version;
  final int roleLevelCap;
  final Map<String, int> unlockMilestones;
  final List<RoleDef> roles;

  SkillTreeDef({
    required this.version,
    required this.roleLevelCap,
    required this.unlockMilestones,
    required this.roles,
  });

  static const Map<String, int> _defaultUnlockMilestones = {
    'pathB_unlock_at': 20,
    'pathC_unlock_at': 30,
    'tier3_upgrades_at': 40,
    'tier4_upgrades_at': 50,
  };

  static SkillTreeDef defaults() {
    TierDef t(int tier, Map<String, dynamic> effect) =>
        TierDef(tier: tier, effect: effect);

    SkillDef passive(String id, String name) => SkillDef(
          skillId: id,
          type: 'passive',
          name: name,
          upgradeTiers: [
            t(1, {'bonus': 5}),
            t(2, {'bonus': 10}),
            t(3, {'bonus': 15}),
            t(4, {'bonus': 20}),
          ],
        );

    SkillDef active(String id, String name, {int usesPerQuiz = 1}) => SkillDef(
          skillId: id,
          type: 'active',
          name: name,
          usesPerQuiz: usesPerQuiz,
          upgradeTiers: [
            t(1, {'power': 1}),
            t(2, {'power': 2}),
            t(3, {'power': 3}),
            t(4, {'power': 4}),
          ],
        );

    PathDef path(String id, String name, List<SkillDef> skills) =>
        PathDef(pathId: id, name: name, skills: skills);

    RoleDef role(String id, String name, String fantasy) => RoleDef(
          roleId: id,
          name: name,
          fantasy: fantasy,
          paths: [
            path('A', 'Путь A', [
              passive('${id}_a_p1', 'Пассив A1'),
              passive('${id}_a_p2', 'Пассив A2'),
              active('${id}_a_act', 'Актив A')
            ]),
            path('B', 'Путь B', [
              passive('${id}_b_p1', 'Пассив B1'),
              passive('${id}_b_p2', 'Пассив B2'),
              active('${id}_b_act', 'Актив B')
            ]),
            path('C', 'Путь C', [
              passive('${id}_c_p1', 'Пассив C1'),
              passive('${id}_c_p2', 'Пассив C2'),
              active('${id}_c_act', 'Актив C')
            ]),
          ],
        );

    return SkillTreeDef(
      version: 'mvp',
      roleLevelCap: 60,
      unlockMilestones: _defaultUnlockMilestones,
      roles: [
        role(
            'explorer', 'Исследователь', 'Лёгкий старт и комфортный прогресс.'),
        role('scientist', 'Учёный',
            'Ставка на точность и серии правильных ответов.'),
        role('adventurer', 'Авантюрист',
            'Риск и повышенные награды за мастерство.'),
        role('time_traveler', 'Путешественник во времени',
            'Нестандартные бонусы для продвинутой игры.'),
      ],
    );
  }

  factory SkillTreeDef.fromJson(Map<String, dynamic> j) {
    final version = (j['version'] as String?) ?? 'mvp';
    final roleLevelCap = (j['roleLevelCap'] as num?)?.toInt() ?? 60;

    final unlockRaw = j['unlockMilestones'];
    final unlockMilestones = unlockRaw is Map
        ? unlockRaw
            .map((k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0))
        : _defaultUnlockMilestones;

    final rolesRaw = j['roles'];
    final roles = (rolesRaw is List && rolesRaw.isNotEmpty)
        ? rolesRaw
            .map((e) => RoleDef.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList()
        : defaults().roles;

    return SkillTreeDef(
      version: version,
      roleLevelCap: roleLevelCap,
      unlockMilestones: unlockMilestones,
      roles: roles,
    );
  }

  RoleDef roleById(String roleId) {
    // FIX: не падать "Bad state: No element" если роль не найдена
    for (final r in roles) {
      if (r.roleId == roleId) return r;
    }
    return roles.first; // fallback
  }
}

class RoleDef {
  final String roleId;
  final String name;
  final String fantasy;
  final List<PathDef> paths;

  RoleDef({
    required this.roleId,
    required this.name,
    required this.fantasy,
    required this.paths,
  });

  factory RoleDef.fromJson(Map<String, dynamic> j) {
    return RoleDef(
      roleId: j['roleId'] as String,
      name: j['name'] as String,
      fantasy: j['fantasy'] as String,
      paths: (j['paths'] as List)
          .map((e) => PathDef.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class PathDef {
  final String pathId; // A/B/C
  final String name;
  final List<SkillDef> skills; // 2 passive + 1 active

  PathDef({required this.pathId, required this.name, required this.skills});

  factory PathDef.fromJson(Map<String, dynamic> j) {
    return PathDef(
      pathId: j['pathId'] as String,
      name: j['name'] as String,
      skills: (j['skills'] as List)
          .map((e) => SkillDef.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class SkillDef {
  final String skillId;
  final String type; // passive/active
  final String name;
  final int? usesPerQuiz;
  final List<TierDef> upgradeTiers;

  SkillDef({
    required this.skillId,
    required this.type,
    required this.name,
    required this.upgradeTiers,
    this.usesPerQuiz,
  });

  factory SkillDef.fromJson(Map<String, dynamic> j) {
    return SkillDef(
      skillId: j['skillId'] as String,
      type: j['type'] as String,
      name: j['name'] as String,
      usesPerQuiz:
          j['usesPerQuiz'] == null ? null : (j['usesPerQuiz'] as num).toInt(),
      upgradeTiers: (j['upgradeTiers'] as List)
          .map((e) => TierDef.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

class TierDef {
  final int tier; // 1..4
  final Map<String, dynamic> effect;

  TierDef({required this.tier, required this.effect});

  factory TierDef.fromJson(Map<String, dynamic> j) {
    return TierDef(
      tier: (j['tier'] as num).toInt(),
      effect: (j['effect'] as Map).map((k, v) => MapEntry(k.toString(), v)),
    );
  }
}

/// ------------------------------------------------------------
/// RoleProgress contract (Data contracts.md section 6)
/// Stored local (LocalOnly). Key: progress.roleProgress
/// ------------------------------------------------------------
class RoleProgress {
  final String activeRoleId;
  final Map<String, SingleRoleProgress> roles;

  RoleProgress({required this.activeRoleId, required this.roles});

  factory RoleProgress.defaults(
      {required List<String> roleIds, required String activeRoleId}) {
    return RoleProgress(
      activeRoleId: activeRoleId,
      roles: {
        for (final id in roleIds)
          id: SingleRoleProgress(
            roleLevel: 1,
            skillPoints: 0,
            paths: {'A': {}, 'B': {}, 'C': {}},
          ),
      },
    );
  }

  RoleProgress copyWith(
      {String? activeRoleId, Map<String, SingleRoleProgress>? roles}) {
    return RoleProgress(
      activeRoleId: activeRoleId ?? this.activeRoleId,
      roles: roles ?? this.roles,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'activeRoleId': activeRoleId,
      'roles': roles.map((k, v) => MapEntry(k, v.toJson())),
    };
  }

  factory RoleProgress.fromJson(Map<String, dynamic> j) {
    return RoleProgress(
      activeRoleId: j['activeRoleId'] as String,
      roles: (j['roles'] as Map<String, dynamic>).map(
        (k, v) =>
            MapEntry(k, SingleRoleProgress.fromJson(v as Map<String, dynamic>)),
      ),
    );
  }
}

class SingleRoleProgress {
  final int roleLevel; // 1..60
  final int skillPoints;
  final Map<String, Map<String, SkillState>>
      paths; // pathId -> skillId -> {tier}

  SingleRoleProgress({
    required this.roleLevel,
    required this.skillPoints,
    required this.paths,
  });

  SingleRoleProgress copyWith({
    int? roleLevel,
    int? skillPoints,
    Map<String, Map<String, SkillState>>? paths,
  }) {
    return SingleRoleProgress(
      roleLevel: roleLevel ?? this.roleLevel,
      skillPoints: skillPoints ?? this.skillPoints,
      paths: paths ?? this.paths,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'roleLevel': roleLevel,
      'skillPoints': skillPoints,
      'paths': paths.map((pathId, skills) => MapEntry(
            pathId,
            skills.map((skillId, st) => MapEntry(skillId, st.toJson())),
          )),
    };
  }

  factory SingleRoleProgress.fromJson(Map<String, dynamic> j) {
    final pathsRaw = (j['paths'] as Map<String, dynamic>);
    final paths = <String, Map<String, SkillState>>{};
    for (final entry in pathsRaw.entries) {
      final skillsRaw = (entry.value as Map<String, dynamic>);
      paths[entry.key] = skillsRaw.map((skillId, st) =>
          MapEntry(skillId, SkillState.fromJson(st as Map<String, dynamic>)));
    }
    // ensure A/B/C exist
    paths.putIfAbsent('A', () => {});
    paths.putIfAbsent('B', () => {});
    paths.putIfAbsent('C', () => {});
    return SingleRoleProgress(
      roleLevel: (j['roleLevel'] as num).toInt(),
      skillPoints: (j['skillPoints'] as num).toInt(),
      paths: paths,
    );
  }

  int tierOf(String pathId, String skillId) =>
      paths[pathId]?[skillId]?.tier ?? 0;
}

class SkillState {
  final int tier; // 0..4
  SkillState({required this.tier});

  Map<String, dynamic> toJson() => {'tier': tier};

  factory SkillState.fromJson(Map<String, dynamic> j) =>
      SkillState(tier: (j['tier'] as num).toInt());
}

/// ------------------------------------------------------------
/// Local store
/// ------------------------------------------------------------
class RoleProgressStore {
  static const _k = StorageKeys.roleProgressJson;
  static const List<String> _roleIds = <String>[
    'explorer',
    'scientist',
    'adventurer',
    'time_traveler',
  ];

  final SharedPreferences prefs;
  RoleProgressStore(this.prefs);

  RoleProgress? loadOrNull() {
    final side = _readFromSideKey();
    final fromSnapshot = _readFromSnapshot();

    if (side == null && fromSnapshot == null) return null;
    if (side == null) return fromSnapshot;
    if (fromSnapshot == null) return side;

    final merged = _mergePreferRicher(side, fromSnapshot);
    // Heal both storages so UI stays in sync on next open.
    save(merged);
    return merged;
  }

  RoleProgress? _readFromSideKey() {
    final s = prefs.getString(_k);
    if (s == null || s.trim().isEmpty) return null;
    try {
      return RoleProgress.fromJson(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  RoleProgress? _readFromSnapshot() {
    final rawSnapshot = prefs.getString(StorageKeys.profileSnapshotJson);
    if (rawSnapshot == null || rawSnapshot.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(rawSnapshot);
      final snap = (decoded is Map && decoded['profileSnapshot'] is Map)
          ? Map<String, dynamic>.from(decoded['profileSnapshot'] as Map)
          : (decoded is Map
              ? Map<String, dynamic>.from(decoded)
              : <String, dynamic>{});
      final rawRoleProgress = snap['roleProgress'];
      if (rawRoleProgress is! Map) return null;

      final roleProgress = Map<String, dynamic>.from(rawRoleProgress);
      final roles = (roleProgress['roles'] is Map)
          ? Map<String, dynamic>.from(roleProgress['roles'] as Map)
          : <String, dynamic>{};
      for (final roleId in _roleIds) {
        roles.putIfAbsent(
          roleId,
          () => <String, dynamic>{
            'roleLevel': 1,
            'skillPoints': 0,
            'paths': <String, dynamic>{
              'A': <String, dynamic>{},
              'B': <String, dynamic>{},
              'C': <String, dynamic>{},
            },
          },
        );
      }
      final activeRoleId = roleProgress['activeRoleId'] as String?;
      roleProgress['activeRoleId'] =
          roles.containsKey(activeRoleId) ? activeRoleId : _roleIds.first;
      roleProgress['roles'] = roles;
      return RoleProgress.fromJson(roleProgress);
    } catch (_) {
      return null;
    }
  }

  int _spentPoints(SingleRoleProgress p) {
    var spent = 0;
    for (final path in p.paths.values) {
      for (final st in path.values) {
        spent += st.tier;
      }
    }
    return spent;
  }

  SingleRoleProgress _preferRicher(
    SingleRoleProgress a,
    SingleRoleProgress b,
  ) {
    final scoreA = a.skillPoints + _spentPoints(a) + a.roleLevel;
    final scoreB = b.skillPoints + _spentPoints(b) + b.roleLevel;
    return scoreA >= scoreB ? a : b;
  }

  RoleProgress _mergePreferRicher(RoleProgress a, RoleProgress b) {
    final mergedRoles = <String, SingleRoleProgress>{};
    for (final id in _roleIds) {
      final ra = a.roles[id];
      final rb = b.roles[id];
      if (ra != null && rb != null) {
        mergedRoles[id] = _preferRicher(ra, rb);
      } else if (ra != null) {
        mergedRoles[id] = ra;
      } else if (rb != null) {
        mergedRoles[id] = rb;
      }
    }
    if (mergedRoles.isEmpty) {
      mergedRoles[a.activeRoleId] = a.roles[a.activeRoleId] ??
          SingleRoleProgress(
            roleLevel: 1,
            skillPoints: 0,
            paths: {'A': {}, 'B': {}, 'C': {}},
          );
    }

    final active = mergedRoles.containsKey(b.activeRoleId)
        ? b.activeRoleId
        : (mergedRoles.containsKey(a.activeRoleId)
            ? a.activeRoleId
            : mergedRoles.keys.first);
    return RoleProgress(activeRoleId: active, roles: mergedRoles);
  }

  Future<void> save(RoleProgress rp) async {
    final encoded = jsonEncode(rp.toJson());
    await prefs.setString(_k, encoded);

    final rawSnapshot = prefs.getString(StorageKeys.profileSnapshotJson);
    if (rawSnapshot == null || rawSnapshot.trim().isEmpty) return;

    try {
      final decoded = jsonDecode(rawSnapshot);
      final wrapped = decoded is Map && decoded['profileSnapshot'] is Map;
      final snap = wrapped
          ? Map<String, dynamic>.from(decoded['profileSnapshot'] as Map)
          : (decoded is Map
              ? Map<String, dynamic>.from(decoded)
              : <String, dynamic>{});

      snap['roleProgress'] = rp.toJson();

      if (wrapped) {
        final root = Map<String, dynamic>.from(decoded);
        root['profileSnapshot'] = snap;
        await prefs.setString(
            StorageKeys.profileSnapshotJson, jsonEncode(root));
      } else {
        await prefs.setString(
          StorageKeys.profileSnapshotJson,
          jsonEncode({'profileSnapshot': snap}),
        );
      }
    } catch (_) {
      // ignore snapshot sync errors, canonical store is progress.roleProgress
    }
  }

  Future<void> clear() async => prefs.remove(_k);
}

/// ------------------------------------------------------------
/// Providers
/// ------------------------------------------------------------
final skillTreeDefProvider = FutureProvider<SkillTreeDef>((ref) async {
  try {
    final raw = await rootBundle.loadString(kSkillTreeAssetPath);
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return SkillTreeDef.defaults();

    final decoded = jsonDecode(trimmed);
    if (decoded is Map<String, dynamic>) return SkillTreeDef.fromJson(decoded);
    if (decoded is Map)
      return SkillTreeDef.fromJson(Map<String, dynamic>.from(decoded));

    return SkillTreeDef.defaults();
  } catch (_) {
    return SkillTreeDef.defaults();
  }
});

final roleProgressStoreProvider =
    FutureProvider<RoleProgressStore>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  return RoleProgressStore(prefs);
});

class RoleSkillTreeController extends StateNotifier<AsyncValue<RoleProgress>> {
  final RoleProgressStore store;
  final SkillTreeDef def;

  RoleSkillTreeController(
      {required this.store,
      required this.def,
      required String initialActiveRoleFromCharacter})
      : super(const AsyncValue.loading()) {
    _init(initialActiveRoleFromCharacter);
  }

  Future<void> _init(String initialActiveRoleFromCharacter) async {
    try {
      final loaded = store.loadOrNull();
      if (loaded != null) {
        state = AsyncValue.data(_sanitize(loaded));
        return;
      }

      final roleIds = def.roles.map((e) => e.roleId).toList();
      final safeActiveRoleId = roleIds.contains(initialActiveRoleFromCharacter)
          ? initialActiveRoleFromCharacter
          : roleIds.first;

      final defaults = RoleProgress.defaults(
        roleIds: roleIds,
        activeRoleId: safeActiveRoleId, // FIX: гарантируем существующую роль
      );

      await store.save(defaults);
      state = AsyncValue.data(defaults);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  RoleProgress _sanitize(RoleProgress rp) {
    // если в дефе добавили новую роль — добавим прогресс
    final roleIds = def.roles.map((e) => e.roleId).toSet();
    final nextRoles = Map<String, SingleRoleProgress>.from(rp.roles);

    // backward compatibility for historical role ids
    int spentPoints(SingleRoleProgress p) {
      var spent = 0;
      for (final path in p.paths.values) {
        for (final st in path.values) {
          spent += st.tier;
        }
      }
      return spent;
    }

    SingleRoleProgress preferRicher(
      SingleRoleProgress a,
      SingleRoleProgress b,
    ) {
      final scoreA = a.skillPoints + spentPoints(a) + a.roleLevel;
      final scoreB = b.skillPoints + spentPoints(b) + b.roleLevel;
      return scoreA >= scoreB ? a : b;
    }

    void aliasCopy(String canonical, String legacy) {
      final canonicalValue = nextRoles[canonical];
      final legacyValue = nextRoles[legacy];
      if (canonicalValue == null && legacyValue != null) {
        nextRoles[canonical] = legacyValue;
      } else if (canonicalValue != null && legacyValue != null) {
        final richer = preferRicher(canonicalValue, legacyValue);
        nextRoles[canonical] = richer;
        nextRoles[legacy] = richer;
      }
      if (legacyValue == null && canonicalValue != null) {
        nextRoles[legacy] = canonicalValue;
      }
    }

    aliasCopy('scientist', 'scholar');
    aliasCopy('adventurer', 'strategist');

    for (final id in roleIds) {
      nextRoles.putIfAbsent(
        id,
        () => SingleRoleProgress(
            roleLevel: 1, skillPoints: 0, paths: {'A': {}, 'B': {}, 'C': {}}),
      );
    }
    // activeRoleId должен существовать
    final aliasActive = switch (rp.activeRoleId) {
      'scholar' => 'scientist',
      'strategist' => 'adventurer',
      _ => rp.activeRoleId,
    };
    final active =
        roleIds.contains(aliasActive) ? aliasActive : def.roles.first.roleId;
    return rp.copyWith(activeRoleId: active, roles: nextRoles);
  }

  // FIX #13: Removed empty unused method
  // ignore: unused_element
  Future<void> _setSelectedRoleForViewing(String roleId) async {
    // Это “выбранная для просмотра/прокачки роль” (Role skill tree screen.md).
    // Не меняем activeRoleId, если вы не хотите — но в доках:
    // “прокачка происходит в контексте выбранной роли, даже если она не активна”.
    // Поэтому UI хранит selectedRole отдельно (в StateProvider ниже).
  }

  Future<void> respecRole(String roleId) async {
    final rp = state.valueOrNull;
    if (rp == null) return;

    final old = rp.roles[roleId]!;
    final refundedPoints = _countSpentPoints(old); // все купленные tiers
    final nextRole = old.copyWith(
      skillPoints: old.skillPoints + refundedPoints,
      paths: {'A': {}, 'B': {}, 'C': {}},
    );

    final next = rp.copyWith(roles: {...rp.roles, roleId: nextRole});
    state = AsyncValue.data(next);
    await store.save(next);
  }

  int _countSpentPoints(SingleRoleProgress r) {
    int spent = 0;
    for (final path in r.paths.values) {
      for (final st in path.values) {
        spent += st.tier; // tier1=1 point, tier2=+1 point, etc. (MVP)
      }
    }
    return spent;
  }

  int _pathRequiredLevel(String pathId) {
    switch (pathId) {
      case 'A':
        return 1;
      case 'B':
        return (def.unlockMilestones['pathB_unlock_at'] ?? 20).clamp(1, 999);
      case 'C':
        return (def.unlockMilestones['pathC_unlock_at'] ?? 30).clamp(1, 999);
      default:
        return 1;
    }
  }

  int _tierRequiredLevel(int tier) {
    if (tier >= 4) {
      return (def.unlockMilestones['tier4_upgrades_at'] ?? 50).clamp(1, 999);
    }
    if (tier >= 3) {
      return (def.unlockMilestones['tier3_upgrades_at'] ?? 40).clamp(1, 999);
    }
    return 1;
  }

  /// Upgrade (1 point per tier) with rules from JSON milestones.
  Future<String?> tryUpgrade({
    required String roleId,
    required String pathId,
    required SkillDef skill,
    required int playerLevel,
  }) async {
    final rp = state.valueOrNull;
    if (rp == null) return 'Прогресс не загружен';

    final roleProg = rp.roles[roleId]!;
    if (roleProg.skillPoints <= 0) return 'Нет очков навыков';

    final currentTier = roleProg.tierOf(pathId, skill.skillId);
    if (currentTier >= 4) return 'Умение уже на максимуме';

    final pathRequiredLevel = _pathRequiredLevel(pathId);
    if (playerLevel < pathRequiredLevel) {
      return 'Путь открывается на уровне $pathRequiredLevel';
    }

    final nextTier = currentTier + 1;
    final tierRequiredLevel = _tierRequiredLevel(nextTier);
    if (playerLevel < tierRequiredLevel) {
      return 'Уровень навыка $nextTier открывается на уровне $tierRequiredLevel';
    }

    final nextPaths = <String, Map<String, SkillState>>{
      for (final e in roleProg.paths.entries)
        e.key: Map<String, SkillState>.from(e.value),
    };
    final p = nextPaths[pathId]!;
    p[skill.skillId] = SkillState(tier: nextTier);

    final nextRole = roleProg.copyWith(
      skillPoints: roleProg.skillPoints - 1,
      paths: nextPaths,
    );

    final next = rp.copyWith(roles: {...rp.roles, roleId: nextRole});
    state = AsyncValue.data(next);
    await store.save(next);
    return null; // ok
  }
}

final selectedRoleForViewingProvider =
    StateProvider.autoDispose<String?>((ref) => null);
final selectedPathForViewingProvider = StateProvider<String>((ref) => 'A');

final roleSkillTreeControllerProvider =
    StateNotifierProvider<RoleSkillTreeController, AsyncValue<RoleProgress>>(
        (ref) {
  final def = ref.watch(skillTreeDefProvider).value;
  final store = ref.watch(roleProgressStoreProvider).value;
  final character = ref.watch(characterFacadeProvider);

  // Пока def/store не готовы — отдаём loading через заглушку, UI всё равно будет ждать AsyncValue.
  if (def == null || store == null) {
    // Создаём временный контроллер нельзя — проще вернуть dummy через throw, но Riverpod требует instance.
    // Поэтому используем минимальный трюк: пока нет данных, держим отдельный loading в UI (через when).
    // Здесь возвращать нельзя null, создадим контроллер на “пустых” объектах невозможно.
    throw StateError('Providers not ready');
  }

  return RoleSkillTreeController(
    store: store,
    def: def,
    initialActiveRoleFromCharacter: character.activeRoleIdFromCharacter,
  );
});

/// ------------------------------------------------------------
/// UI
/// ------------------------------------------------------------
const int _kSkillTreeGateLevel = 1;

Future<int> _readPlayerLevel() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(StorageKeys.profileSnapshotJson);
  if (raw == null || raw.trim().isEmpty) return 1;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['profileSnapshot'] is Map) {
      final snap = Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
      return (snap['playerLevel'] as num?)?.toInt() ?? 1;
    }
    if (decoded is Map) {
      final snap = Map<String, dynamic>.from(decoded);
      return (snap['playerLevel'] as num?)?.toInt() ?? 1;
    }
  } catch (_) {}
  return 1;
}

Future<String?> _readCharacterRoleId() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(StorageKeys.profileSnapshotJson);
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    Map<String, dynamic>? snap;
    if (decoded is Map && decoded['profileSnapshot'] is Map) {
      snap = Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
    } else if (decoded is Map) {
      snap = Map<String, dynamic>.from(decoded);
    }
    if (snap == null) return null;
    final c = snap['character'];
    if (c is! Map) return null;
    final roleId = c['roleId'];
    if (roleId is! String || roleId.isEmpty) return null;
    return switch (roleId) {
      'scholar' => 'scientist',
      'strategist' => 'adventurer',
      _ => roleId,
    };
  } catch (_) {}
  return null;
}

class RoleSkillTreeScreen extends ConsumerWidget {
  const RoleSkillTreeScreen({super.key});

  static const routeName = '/role-skill-tree';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appStateProvider);
    final character = ref.watch(characterFacadeProvider);

    // Запрет: нельзя во время Quiz
    if (appState == AppState.quizActive || appState == AppState.results) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
      return const Scaffold(body: SizedBox.shrink());
    }

    // Запрет: нельзя без персонажа
    if (!character.hasCharacter) {
      return Scaffold(
        appBar: const KumoAppBar(title: 'Навыки роли', lightTheme: true),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Сначала нужно создать персонажа.'),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () =>
                      Navigator.of(context).pushNamed('/create-character'),
                  child: const Text('Создать персонажа'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final defAsync = ref.watch(skillTreeDefProvider);

    return defAsync.when(
      data: (def) {
        // Контроллер может throw пока store не готов: защитим UI
        final storeAsync = ref.watch(roleProgressStoreProvider);
        return storeAsync.when(
          data: (_) => _RoleSkillTreeLoaded(def: def),
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) =>
              Scaffold(body: Center(child: Text('Ошибка хранилища: $e'))),
        );
      },
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
          body: Center(child: Text('Ошибка загрузки дерева навыков: $e'))),
    );
  }
}

class _RoleSkillTreeLoaded extends ConsumerWidget {
  final SkillTreeDef def;
  const _RoleSkillTreeLoaded({required this.def});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AsyncValue<RoleProgress> rpAsync;
    try {
      rpAsync = ref.watch(roleSkillTreeControllerProvider);
    } catch (_) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return rpAsync.when(
      data: (rp) {
        final selected = ref.watch(selectedRoleForViewingProvider);

        final roleIds = def.roles.map((e) => e.roleId).toSet();
        final safeActive = roleIds.contains(rp.activeRoleId)
            ? rp.activeRoleId
            : def.roles.first.roleId;
        // FIX: если selected стал невалидным (например, деф обновили) — сбросить
        if (selected != null && !roleIds.contains(selected)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            ref.read(selectedRoleForViewingProvider.notifier).state = null;
          });
        }

        return FutureBuilder<String?>(
          future: _readCharacterRoleId(),
          builder: (context, roleSnapshot) {
            final profileRoleId = roleSnapshot.data;
            final effectiveActive =
                (profileRoleId != null && roleIds.contains(profileRoleId))
                    ? profileRoleId
                    : safeActive;
            final effectiveViewingRoleId = selected ?? effectiveActive;
            final effectiveRoleDef = def.roleById(effectiveViewingRoleId);
            final effectiveRoleProg = rp.roles[effectiveViewingRoleId] ??
                SingleRoleProgress(
                  roleLevel: 1,
                  skillPoints: 0,
                  paths: {'A': {}, 'B': {}, 'C': {}},
                );

            return FutureBuilder<int>(
              future: _readPlayerLevel(),
              builder: (context, snapshot) {
                final playerLevel = snapshot.data ?? 1;
                if (playerLevel < _kSkillTreeGateLevel) {
                  return Scaffold(
                    backgroundColor: const Color(0xFFF6F7FB),
                    appBar:
                        const KumoAppBar(title: 'Таланты', lightTheme: true),
                    body: SafeArea(
                      top: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Таланты доступны с 1 уровня',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 18),
                              ),
                              const SizedBox(height: 8),
                              Text('Ваш уровень: $playerLevel'),
                              const SizedBox(height: 16),
                              ElevatedButton(
                                onPressed: () =>
                                    Navigator.of(context).maybePop(),
                                child: const Text('Закрыть'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }

                PathDef pickPath(String id) {
                  return effectiveRoleDef.paths.firstWhere(
                    (p) => p.pathId == id,
                    orElse: () => effectiveRoleDef.paths.isNotEmpty
                        ? effectiveRoleDef.paths.first
                        : PathDef(pathId: id, name: 'Путь $id', skills: []),
                  );
                }

                final pathA = pickPath('A');
                final pathB = pickPath('B');
                final pathC = pickPath('C');

                return Scaffold(
                  backgroundColor: const Color(0xFFF3F4F8),
                  appBar: KumoAppBar(
                    title: 'Таланты',
                    lightTheme: true,
                    trailing: IconButton(
                      tooltip: 'Информация',
                      onPressed: () => _showRoleInfo(context, effectiveRoleDef),
                      icon:
                          const Icon(Icons.info_outline, color: Colors.black54),
                    ),
                  ),
                  body: SafeArea(
                    top: false,
                    child: Column(
                      children: [
                        const SizedBox(height: 8),
                        _roleSelector(ref, rp, effectiveViewingRoleId),
                        const SizedBox(height: 8),
                        _skillPointsPill(points: effectiveRoleProg.skillPoints),
                        const SizedBox(height: 10),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Container(
                              padding:
                                  const EdgeInsets.fromLTRB(12, 14, 12, 16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE9F1FA),
                                borderRadius: BorderRadius.circular(18),
                                border:
                                    Border.all(color: const Color(0x22000000)),
                              ),
                              child: _skillTreeAllPaths(
                                context: context,
                                ref: ref,
                                def: def,
                                roleDef: effectiveRoleDef,
                                roleProg: effectiveRoleProg,
                                playerLevel: playerLevel,
                                pathA: pathA,
                                pathB: pathB,
                                pathC: pathC,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            'Путь B открывается на ${_pathRequiredLevel(def, 'B')} уровне, путь C — на ${_pathRequiredLevel(def, 'C')}',
                            style: const TextStyle(color: Colors.black54),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) =>
          Scaffold(body: Center(child: Text('Ошибка прогресса: $e'))),
    );
  }

  Widget _roleSelector(WidgetRef ref, RoleProgress rp, String viewingRoleId) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: def.roles.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final r = def.roles[i];
          final active = r.roleId == viewingRoleId;
          return ChoiceChip(
            label: Text(_ruRoleName(r.name)),
            selected: active,
            onSelected: (_) => ref
                .read(selectedRoleForViewingProvider.notifier)
                .state = r.roleId,
          );
        },
      ),
    );
  }

  // _topHeader removed — replaced by KumoAppBar in Scaffold.appBar

  Widget _skillPointsPill({required int points}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x22000000)),
        boxShadow: const [
          BoxShadow(
              blurRadius: 8, offset: Offset(0, 4), color: Color(0x12000000)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.auto_awesome, size: 18),
          const SizedBox(width: 6),
          Text('Очки навыков: $points',
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _skillTreeAllPaths({
    required BuildContext context,
    required WidgetRef ref,
    required SkillTreeDef def,
    required RoleDef roleDef,
    required SingleRoleProgress roleProg,
    required int playerLevel,
    required PathDef pathA,
    required PathDef pathB,
    required PathDef pathC,
  }) {
    final paths = <PathDef>[pathA, pathB, pathC];
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 20),
      itemCount: paths.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        final pathDef = paths[i];
        final requiredLevel = _pathRequiredLevel(def, pathDef.pathId);
        final unlocked = playerLevel >= requiredLevel;

        return Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x22000000)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Путь ${pathDef.pathId} · ${_ruPathName(pathDef.name)}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                  ),
                  _levelChip(requiredLevel, unlocked),
                ],
              ),
              const SizedBox(height: 10),
              for (int s = 0; s < pathDef.skills.length; s++) ...[
                _talentNode(
                  context: context,
                  ref: ref,
                  def: def,
                  roleDef: roleDef,
                  roleProg: roleProg,
                  pathDef: pathDef,
                  skill: pathDef.skills[s],
                  playerLevel: playerLevel,
                  requiredLevel: requiredLevel,
                ),
                if (s != pathDef.skills.length - 1)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Center(
                      child: SizedBox(
                        width: 2,
                        height: 20,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: Color(0x33000000)),
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  int _pathRequiredLevel(SkillTreeDef def, String pathId) {
    switch (pathId) {
      case 'A':
        return 1;
      case 'B':
        return (def.unlockMilestones['pathB_unlock_at'] ?? 20).clamp(1, 999);
      case 'C':
        return (def.unlockMilestones['pathC_unlock_at'] ?? 30).clamp(1, 999);
      default:
        return 1;
    }
  }

  int _tierRequiredLevel(SkillTreeDef def, int tier) {
    if (tier >= 4) {
      return (def.unlockMilestones['tier4_upgrades_at'] ?? 50).clamp(1, 999);
    }
    if (tier >= 3) {
      return (def.unlockMilestones['tier3_upgrades_at'] ?? 40).clamp(1, 999);
    }
    return 1;
  }

  String? _upgradeLockReason({
    required SkillTreeDef def,
    required int playerLevel,
    required String pathId,
    required int currentTier,
    required int requiredLevel,
  }) {
    if (currentTier >= 4) return null;
    if (playerLevel < requiredLevel) {
      return 'Путь открывается на уровне $requiredLevel';
    }
    final nextTier = currentTier + 1;
    final tierRequired = _tierRequiredLevel(def, nextTier);
    if (playerLevel < tierRequired) {
      return 'Уровень навыка $nextTier открывается на уровне $tierRequired';
    }
    return null;
  }

  Widget _levelChip(int level, bool reached) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: reached ? const Color(0xFF1C1F2A) : const Color(0xFFB8B8B8),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        'Ур. $level',
        style: const TextStyle(
            color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
      ),
    );
  }

  Widget _talentNode({
    required BuildContext context,
    required WidgetRef ref,
    required SkillTreeDef def,
    required RoleDef roleDef,
    required SingleRoleProgress roleProg,
    required PathDef pathDef,
    required SkillDef skill,
    required int playerLevel,
    required int requiredLevel,
  }) {
    final tier = roleProg.tierOf(pathDef.pathId, skill.skillId);
    final lockReason = _upgradeLockReason(
      def: def,
      playerLevel: playerLevel,
      pathId: pathDef.pathId,
      currentTier: tier,
      requiredLevel: requiredLevel,
    );
    final locked = lockReason != null;
    final isMaxed = tier >= 4;
    final available = !locked && !isMaxed;
    final color = locked
        ? const Color(0xFFD0D2D8)
        : tier >= 3
            ? const Color(0xFF9BC9FF)
            : tier > 0
                ? const Color(0xFF9FE7B3)
                : const Color(0xFFE7ECF4);

    final borderColor =
        locked ? const Color(0xFFB7BBC3) : const Color(0xFF7B808C);
    final icon = locked
        ? Icons.lock_outline
        : (skill.type == 'active' ? Icons.bolt_rounded : Icons.shield_rounded);

    return InkWell(
      onTap: () => _openSkillSheet(
        context: context,
        ref: ref,
        def: def,
        roleDef: roleDef,
        roleProg: roleProg,
        pathId: pathDef.pathId,
        skill: skill,
        playerLevel: playerLevel,
        requiredLevel: requiredLevel,
      ),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFD),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x1F000000)),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor, width: 1.2),
              ),
              child: Icon(icon,
                  size: 22,
                  color: locked ? Colors.white : const Color(0xFF1C1F2A)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _ruSkillName(skill.name),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: locked ? Colors.black45 : Colors.black87,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isMaxed ? 'Уровень 4 / 4' : 'Уровень $tier / 4',
                    style: const TextStyle(
                        fontSize: 11, color: Colors.black54, height: 1.2),
                  ),
                  if (lockReason != null)
                    Text(
                      lockReason,
                      style: const TextStyle(
                          fontSize: 11, color: Colors.black45, height: 1.2),
                    ),
                ],
              ),
            ),
            if (available)
              const Icon(Icons.chevron_right_rounded,
                  color: Colors.black38, size: 22),
          ],
        ),
      ),
    );
  }

  void _showRoleInfo(BuildContext context, RoleDef roleDef) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_ruRoleName(roleDef.name),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(roleDef.fantasy),
          ],
        ),
      ),
    );
  }

  void _openSkillSheet({
    required BuildContext context,
    required WidgetRef ref,
    required SkillTreeDef def,
    required RoleDef roleDef,
    required SingleRoleProgress roleProg,
    required String pathId,
    required SkillDef skill,
    required int playerLevel,
    required int requiredLevel,
  }) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) {
        final currentTier = roleProg.tierOf(pathId, skill.skillId);
        final isMaxed = currentTier >= 4;

        final lockReason = _upgradeLockReason(
          def: def,
          playerLevel: playerLevel,
          pathId: pathId,
          currentTier: currentTier,
          requiredLevel: requiredLevel,
        );
        final canUpgrade =
            !isMaxed && lockReason == null && roleProg.skillPoints > 0;

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_ruSkillName(skill.name),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(skill.type == 'active'
                  ? 'Активный навык'
                  : 'Пассивный навык'),
              if (skill.type == 'active' && skill.usesPerQuiz != null) ...[
                const SizedBox(height: 6),
                Text('Использований за квиз: ${skill.usesPerQuiz}'),
              ],
              const SizedBox(height: 12),
              Text('Текущий уровень: $currentTier / 4'),
              const SizedBox(height: 10),
              _tiersList(skill, currentTier),
              const SizedBox(height: 12),
              if (lockReason != null) ...[
                Text(lockReason, style: const TextStyle(color: Colors.black54)),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: canUpgrade
                          ? () async {
                              final controller = ref.read(
                                  roleSkillTreeControllerProvider.notifier);

                              // В доке: прокачка в контексте выбранной роли (viewing role).
                              final roleId = roleDef.roleId;
                              final err = await controller.tryUpgrade(
                                roleId: roleId,
                                pathId: pathId,
                                skill: skill,
                                playerLevel: playerLevel,
                              );

                              if (context.mounted) {
                                if (err != null) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(err)));
                                } else {
                                  Navigator.of(context).pop();
                                }
                              }
                            }
                          : null,
                      child: Text(isMaxed
                          ? 'Макс'
                          : (lockReason != null
                              ? 'Недоступно'
                              : 'Улучшить (1 очко)')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _tiersList(SkillDef skill, int currentTier) {
    return Column(
      children: skill.upgradeTiers.map((t) {
        final active = t.tier <= currentTier;
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            radius: 14,
            child: Text('${t.tier}', style: const TextStyle(fontSize: 12)),
          ),
          title: Text(_effectToText(t.effect)),
          subtitle: active ? const Text('Получено') : null,
          trailing: active ? const Icon(Icons.check, size: 18) : null,
        );
      }).toList(),
    );
  }

  String _effectToText(Map<String, dynamic> effect) {
    final entries = effect.entries.toList();
    if (entries.isEmpty) return '—';
    String keyRu(String key) {
      switch (key) {
        case 'mistake_penalty_reduction':
          return 'Снижение штрафа за ошибку';
        case 'xp_bonus':
          return 'Бонус XP';
        case 'eliminate_answers':
          return 'Убрать вариантов';
        case 'cooldown_reduction':
          return 'Снижение отката';
        case 'time_bonus':
          return 'Бонус ко времени';
        case 'combo_loss_reduction':
          return 'Снижение потери серии';
        case 'extra_time_sec':
          return 'Дополнительное время (сек)';
        case 'perfect_answer_xp_bonus':
          return 'Бонус XP за идеальный ответ';
        case 'retry_penalty_reduction':
          return 'Снижение штрафа за повтор';
        case 'ignore_first_mistake':
          return 'Игнорировать первую ошибку';
        case 'xp_penalty':
          return 'Штраф XP';
        default:
          return key.replaceAll('_', ' ');
      }
    }

    String valueRu(dynamic value) {
      if (value is bool) return value ? 'Да' : 'Нет';
      if (value is num) {
        if (value >= 0 && value <= 1) {
          return '${(value * 100).toStringAsFixed(0)}%';
        }
        return '$value';
      }
      return '$value';
    }

    if (entries.length == 1) {
      return '${keyRu(entries[0].key)}: ${valueRu(entries[0].value)}';
    }
    return entries
        .map((e) => '${keyRu(e.key)}: ${valueRu(e.value)}')
        .join(', ');
  }

  String _ruRoleName(String name) {
    switch (name.trim().toLowerCase()) {
      case 'scholar':
        return 'Учёный';
      case 'scientist':
        return 'Учёный';
      case 'explorer':
        return 'Исследователь';
      case 'adventurer':
      case 'strategist':
        return 'Авантюрист';
      case 'time traveler':
      case 'time_traveler':
        return 'Путешественник во времени';
      default:
        return name;
    }
  }

  String _ruPathName(String name) {
    switch (name.trim().toLowerCase()) {
      case 'analysis':
        return 'Анализ';
      case 'consistency':
        return 'Стабильность';
      case 'mastery':
        return 'Мастерство';
      default:
        return name;
    }
  }

  String _ruSkillName(String name) {
    switch (name.trim().toLowerCase()) {
      case 'deep reading':
        return 'Глубокое чтение';
      case 'fact memory':
        return 'Память на факты';
      case 'eliminate wrong answer':
        return 'Убрать неверный вариант';
      case 'stable focus':
        return 'Устойчивый фокус';
      case 'cold mind':
        return 'Холодный разум';
      case 'extra thinking time':
        return 'Дополнительное время';
      case 'perfect recall':
        return 'Идеальное воспоминание';
      case 'long-term knowledge':
        return 'Долгая память';
      case 'second chance':
        return 'Второй шанс';
      default:
        return name;
    }
  }
}
