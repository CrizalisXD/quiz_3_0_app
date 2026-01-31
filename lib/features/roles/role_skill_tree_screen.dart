import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ------------------------------------------------------------
/// AppState (AppStateRules.md): запрет открытия во время Quiz
/// ------------------------------------------------------------
enum AppState { idle, quizActive, results }

final appStateProvider = StateProvider<AppState>((ref) => AppState.idle);

/// ------------------------------------------------------------
/// Character gate (Role skill tree screen.md): нельзя без персонажа
/// В проекте у вас уже есть текущий пользователь/персонаж.
/// Здесь — фасад, который нужно подменить на вашу реализацию.
/// ------------------------------------------------------------
abstract class CharacterFacade {
  bool get hasCharacter;
  String? get characterName;
  String get activeRoleIdFromCharacter; // роль, выбранная при создании/в профиле
}

final characterFacadeProvider = Provider<CharacterFacade>((ref) => _NoopCharacterFacade());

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
    TierDef t(int tier, Map<String, dynamic> effect) => TierDef(tier: tier, effect: effect);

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

    PathDef path(String id, String name, List<SkillDef> skills) => PathDef(pathId: id, name: name, skills: skills);

    RoleDef role(String id, String name, String fantasy) => RoleDef(
          roleId: id,
          name: name,
          fantasy: fantasy,
          paths: [
            path('A', 'Путь A', [passive('${id}_a_p1', 'Пассив A1'), passive('${id}_a_p2', 'Пассив A2'), active('${id}_a_act', 'Актив A')]),
            path('B', 'Путь B', [passive('${id}_b_p1', 'Пассив B1'), passive('${id}_b_p2', 'Пассив B2'), active('${id}_b_act', 'Актив B')]),
            path('C', 'Путь C', [passive('${id}_c_p1', 'Пассив C1'), passive('${id}_c_p2', 'Пассив C2'), active('${id}_c_act', 'Актив C')]),
          ],
        );

    return SkillTreeDef(
      version: 'mvp',
      roleLevelCap: 60,
      unlockMilestones: _defaultUnlockMilestones,
      roles: [
        role('explorer', 'Исследователь', 'Лёгкий старт и комфортный прогресс.'),
        role('scientist', 'Учёный', 'Ставка на точность и серии правильных ответов.'),
        role('adventurer', 'Авантюрист', 'Риск и повышенные награды за мастерство.'),
        role('time_traveler', 'Путешественник во времени', 'Нестандартные бонусы для продвинутой игры.'),
      ],
    );
  }

  factory SkillTreeDef.fromJson(Map<String, dynamic> j) {
    final version = (j['version'] as String?) ?? 'mvp';
    final roleLevelCap = (j['roleLevelCap'] as num?)?.toInt() ?? 60;

    final unlockRaw = j['unlockMilestones'];
    final unlockMilestones = unlockRaw is Map
        ? unlockRaw.map((k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0))
        : _defaultUnlockMilestones;

    final rolesRaw = j['roles'];
    final roles = (rolesRaw is List && rolesRaw.isNotEmpty)
        ? rolesRaw.map((e) => RoleDef.fromJson(Map<String, dynamic>.from(e as Map))).toList()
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
      paths: (j['paths'] as List).map((e) => PathDef.fromJson(e as Map<String, dynamic>)).toList(),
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
      skills: (j['skills'] as List).map((e) => SkillDef.fromJson(e as Map<String, dynamic>)).toList(),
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
      usesPerQuiz: j['usesPerQuiz'] == null ? null : (j['usesPerQuiz'] as num).toInt(),
      upgradeTiers: (j['upgradeTiers'] as List).map((e) => TierDef.fromJson(e as Map<String, dynamic>)).toList(),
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

  factory RoleProgress.defaults({required List<String> roleIds, required String activeRoleId}) {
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

  RoleProgress copyWith({String? activeRoleId, Map<String, SingleRoleProgress>? roles}) {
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
        (k, v) => MapEntry(k, SingleRoleProgress.fromJson(v as Map<String, dynamic>)),
      ),
    );
  }
}

class SingleRoleProgress {
  final int roleLevel; // 1..60
  final int skillPoints;
  final Map<String, Map<String, SkillState>> paths; // pathId -> skillId -> {tier}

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
      paths[entry.key] = skillsRaw.map((skillId, st) => MapEntry(skillId, SkillState.fromJson(st as Map<String, dynamic>)));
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

  int tierOf(String pathId, String skillId) => paths[pathId]?[skillId]?.tier ?? 0;
}

class SkillState {
  final int tier; // 0..4
  SkillState({required this.tier});

  Map<String, dynamic> toJson() => {'tier': tier};

  factory SkillState.fromJson(Map<String, dynamic> j) => SkillState(tier: (j['tier'] as num).toInt());
}

/// ------------------------------------------------------------
/// Local store
/// ------------------------------------------------------------
class RoleProgressStore {
  static const _k = 'progress.roleProgress';

  final SharedPreferences prefs;
  RoleProgressStore(this.prefs);

  RoleProgress? loadOrNull() {
    final s = prefs.getString(_k);
    if (s == null || s.trim().isEmpty) return null;
    return RoleProgress.fromJson(jsonDecode(s) as Map<String, dynamic>);
  }

  Future<void> save(RoleProgress rp) async {
    await prefs.setString(_k, jsonEncode(rp.toJson()));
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
    if (decoded is Map) return SkillTreeDef.fromJson(Map<String, dynamic>.from(decoded));

    return SkillTreeDef.defaults();
  } catch (_) {
    return SkillTreeDef.defaults();
  }
});

final roleProgressStoreProvider = FutureProvider<RoleProgressStore>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  return RoleProgressStore(prefs);
});

class RoleSkillTreeController extends StateNotifier<AsyncValue<RoleProgress>> {
  final RoleProgressStore store;
  final SkillTreeDef def;

  RoleSkillTreeController({required this.store, required this.def, required String initialActiveRoleFromCharacter})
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
      final safeActiveRoleId =
          roleIds.contains(initialActiveRoleFromCharacter) ? initialActiveRoleFromCharacter : roleIds.first;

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
    for (final id in roleIds) {
      nextRoles.putIfAbsent(
        id,
        () => SingleRoleProgress(roleLevel: 1, skillPoints: 0, paths: {'A': {}, 'B': {}, 'C': {}}),
      );
    }
    // activeRoleId должен существовать
    final active = roleIds.contains(rp.activeRoleId) ? rp.activeRoleId : def.roles.first.roleId;
    return rp.copyWith(activeRoleId: active, roles: nextRoles);
  }

  Future<void> setSelectedRoleForViewing(String roleId) async {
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

  /// Upgrade (1 point per tier) with rules from JSON milestones.
  Future<String?> tryUpgrade({
    required String roleId,
    required String pathId,
    required SkillDef skill,
  }) async {
    final rp = state.valueOrNull;
    if (rp == null) return 'Progress not loaded';

    final roleProg = rp.roles[roleId]!;
    if (roleProg.skillPoints <= 0) return 'Нет очков навыков';

    final currentTier = roleProg.tierOf(pathId, skill.skillId);
    if (currentTier >= 4) return 'Умение уже на максимуме';

    // Unlock gates:
    final lockReason = _lockReason(def, roleProg.roleLevel, pathId, currentTier + 1);
    if (lockReason != null) return lockReason;

    final nextTier = currentTier + 1;

    final nextPaths = <String, Map<String, SkillState>>{
      for (final e in roleProg.paths.entries) e.key: Map<String, SkillState>.from(e.value),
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

  String? _lockReason(SkillTreeDef def, int roleLevel, String pathId, int upgradingToTier) {
    // Path unlock
    if (pathId == 'B' && roleLevel < (def.unlockMilestones['pathB_unlock_at'] ?? 20)) {
      return 'Открывается на уровне роли ${def.unlockMilestones['pathB_unlock_at'] ?? 20}';
    }
    if (pathId == 'C' && roleLevel < (def.unlockMilestones['pathC_unlock_at'] ?? 30)) {
      return 'Открывается на уровне роли ${def.unlockMilestones['pathC_unlock_at'] ?? 30}';
    }

    // Tier gating
    if (upgradingToTier >= 3 && roleLevel < (def.unlockMilestones['tier3_upgrades_at'] ?? 40)) {
      return 'Tier 3 доступен на уровне роли ${def.unlockMilestones['tier3_upgrades_at'] ?? 40}';
    }
    if (upgradingToTier >= 4 && roleLevel < (def.unlockMilestones['tier4_upgrades_at'] ?? 50)) {
      return 'Tier 4 доступен на уровне роли ${def.unlockMilestones['tier4_upgrades_at'] ?? 50}';
    }
    return null;
  }
}

final selectedRoleForViewingProvider = StateProvider<String?>((ref) => null);

final roleSkillTreeControllerProvider =
    StateNotifierProvider<RoleSkillTreeController, AsyncValue<RoleProgress>>((ref) {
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
class RoleSkillTreeScreen extends ConsumerWidget {
  const RoleSkillTreeScreen({super.key});

  static const routeName = '/role-skill-tree';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appState = ref.watch(appStateProvider);
    final character = ref.watch(characterFacadeProvider);

    // Запрет: нельзя во время Quiz
    if (appState == AppState.quizActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
      return const Scaffold(body: SizedBox.shrink());
    }

    // Запрет: нельзя без персонажа
    if (!character.hasCharacter) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Навыки роли'),
          leading: BackButton(onPressed: () => Navigator.of(context).maybePop()),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Сначала нужно создать персонажа.'),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pushNamed('/create-character'),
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
          loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => Scaffold(body: Center(child: Text('Store error: $e'))),
        );
      },
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Skill tree load error: $e'))),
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
        final safeActive = roleIds.contains(rp.activeRoleId) ? rp.activeRoleId : def.roles.first.roleId;
        final viewingRoleId = (selected != null && roleIds.contains(selected)) ? selected : safeActive;

        // FIX: если selected стал невалидным (например, деф обновили) — сбросить
        if (selected != null && !roleIds.contains(selected)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            ref.read(selectedRoleForViewingProvider.notifier).state = null;
          });
        }

        final roleDef = def.roleById(viewingRoleId);
        final roleProg = rp.roles[viewingRoleId] ?? rp.roles[safeActive] ?? rp.roles.values.first;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Навыки роли'),
            leading: BackButton(onPressed: () => Navigator.of(context).maybePop()),
            actions: [
              IconButton(
                tooltip: 'Информация',
                onPressed: () => _showRoleInfo(context, roleDef),
                icon: const Icon(Icons.info_outline),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              _roleSelector(ref, rp, viewingRoleId),
              const SizedBox(height: 12),
              _roleSummaryCard(roleDef: roleDef, roleProg: roleProg, cap: def.roleLevelCap),
              const SizedBox(height: 12),
              _skillPointsCard(points: roleProg.skillPoints),
              const SizedBox(height: 16),
              _skillTreeGrid(
                context: context,
                ref: ref,
                def: def,
                roleDef: roleDef,
                roleProg: roleProg,
              ),
              const SizedBox(height: 16),
              _bottomActions(context, ref, viewingRoleId),
            ],
          ),
        );
      },
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Progress error: $e'))),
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
            label: Text(r.name),
            selected: active,
            onSelected: (_) => ref.read(selectedRoleForViewingProvider.notifier).state = r.roleId,
          );
        },
      ),
    );
  }

  Widget _roleSummaryCard({required RoleDef roleDef, required SingleRoleProgress roleProg, required int cap}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(roleDef.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(roleDef.fantasy, maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 10),
            Text('Role Level: ${roleProg.roleLevel} / $cap'),
          ],
        ),
      ),
    );
  }

  Widget _skillPointsCard({required int points}) {
    return Card(
      child: ListTile(
        title: const Text('Очки навыков'),
        subtitle: const Text('Очки выдаются за рост уровня роли и достижения'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.auto_awesome, size: 18),
            const SizedBox(width: 6),
            Text('$points', style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  Widget _skillTreeGrid({
    required BuildContext context,
    required WidgetRef ref,
    required SkillTreeDef def,
    required RoleDef roleDef,
    required SingleRoleProgress roleProg,
  }) {
    // 3 колонки: Path A/B/C, каждая из 3 узлов (2 passive + 1 active)
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: roleDef.paths.map((path) {
        final lockedPathReason = _pathLockedReason(def, roleProg.roleLevel, path.pathId);
        final pathLocked = lockedPathReason != null;

        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              children: [
                Text(path.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                for (int i = 0; i < path.skills.length; i++) ...[
                  _SkillNode(
                    def: def,
                    roleProg: roleProg,
                    pathId: path.pathId,
                    skill: path.skills[i],
                    pathLockedReason: lockedPathReason,
                    onTap: () => _openSkillSheet(
                      context: context,
                      ref: ref,
                      def: def,
                      roleDef: roleDef,
                      roleProg: roleProg,
                      pathId: path.pathId,
                      skill: path.skills[i],
                      pathLockedReason: lockedPathReason,
                    ),
                  ),
                  if (i < path.skills.length - 1) ...[
                    const SizedBox(height: 6),
                    _connectorLine(enabled: !pathLocked),
                    const SizedBox(height: 6),
                  ],
                ],
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _connectorLine({required bool enabled}) {
    return Container(
      height: 18,
      width: 2,
      decoration: BoxDecoration(
        color: enabled ? Colors.black54 : Colors.black26,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  String? _pathLockedReason(SkillTreeDef def, int roleLevel, String pathId) {
    if (pathId == 'B' && roleLevel < (def.unlockMilestones['pathB_unlock_at'] ?? 20)) {
      return 'Открывается на уровне роли ${def.unlockMilestones['pathB_unlock_at'] ?? 20}';
    }
    if (pathId == 'C' && roleLevel < (def.unlockMilestones['pathC_unlock_at'] ?? 30)) {
      return 'Открывается на уровне роли ${def.unlockMilestones['pathC_unlock_at'] ?? 30}';
    }
    return null;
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
            Text(roleDef.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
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
    required String? pathLockedReason,
  }) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) {
        final currentTier = roleProg.tierOf(pathId, skill.skillId);
        final nextTier = (currentTier + 1).clamp(1, 4);
        final isMaxed = currentTier >= 4;

        final lockReason = pathLockedReason ?? _tierLockedReason(def, roleProg.roleLevel, nextTier);
        final canUpgrade = !isMaxed && lockReason == null && roleProg.skillPoints > 0;

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(skill.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(skill.type == 'active' ? 'Active (helper)' : 'Passive'),
              if (skill.type == 'active' && skill.usesPerQuiz != null) ...[
                const SizedBox(height: 6),
                Text('Uses per quiz: ${skill.usesPerQuiz}'),
              ],
              const SizedBox(height: 12),
              Text('Текущий tier: $currentTier / 4'),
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
                              final controller = ref.read(roleSkillTreeControllerProvider.notifier);

                              // В доке: прокачка в контексте выбранной роли (viewing role).
                              final roleId = roleDef.roleId;
                              final err = await controller.tryUpgrade(
                                roleId: roleId,
                                pathId: pathId,
                                skill: skill,
                              );

                              if (context.mounted) {
                                if (err != null) {
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
                                } else {
                                  Navigator.of(context).pop();
                                }
                              }
                            }
                          : null,
                      child: Text(isMaxed ? 'Maxed' : 'Улучшить (1 очко)'),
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

  String? _tierLockedReason(SkillTreeDef def, int roleLevel, int upgradingToTier) {
    if (upgradingToTier >= 3 && roleLevel < (def.unlockMilestones['tier3_upgrades_at'] ?? 40)) {
      return 'Tier 3 доступен на уровне роли ${def.unlockMilestones['tier3_upgrades_at'] ?? 40}';
    }
    if (upgradingToTier >= 4 && roleLevel < (def.unlockMilestones['tier4_upgrades_at'] ?? 50)) {
      return 'Tier 4 доступен на уровне роли ${def.unlockMilestones['tier4_upgrades_at'] ?? 50}';
    }
    return null;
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
    // MVP: эффект показываем как “key: value”
    // В реальном проекте лучше сделать маппинг key->локализованный текст.
    final entries = effect.entries.toList();
    if (entries.isEmpty) return '—';
    if (entries.length == 1) return '${entries[0].key}: ${entries[0].value}';
    return entries.map((e) => '${e.key}: ${e.value}').join(', ');
  }

  Widget _bottomActions(BuildContext context, WidgetRef ref, String viewingRoleId) {
    return SafeArea(
      top: false,
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                final ok = await _confirm(context, 'Сбросить навыки этой роли? Очки будут возвращены.');
                if (!ok) return;
                await ref.read(roleSkillTreeControllerProvider.notifier).respecRole(viewingRoleId);
              },
              child: const Text('Сбросить навыки'),
            ),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirm(BuildContext context, String text) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Подтверждение'),
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Сбросить')),
        ],
      ),
    );
    return res ?? false;
  }
}

class _SkillNode extends StatelessWidget {
  final SkillTreeDef def;
  final SingleRoleProgress roleProg;
  final String pathId;
  final SkillDef skill;
  final String? pathLockedReason;
  final VoidCallback onTap;

  const _SkillNode({
    required this.def,
    required this.roleProg,
    required this.pathId,
    required this.skill,
    required this.pathLockedReason,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final currentTier = roleProg.tierOf(pathId, skill.skillId);
    final isMaxed = currentTier >= 4;

    final lockedByPath = pathLockedReason != null;
    final lockedByTier = _tierLocked(def, roleProg.roleLevel, currentTier == 0 ? 1 : currentTier);
    final locked = lockedByPath || lockedByTier;

    final bg = locked ? Colors.black12 : Colors.white;
    final border = isMaxed ? Colors.amber : (locked ? Colors.black26 : Colors.black54);

    return InkWell(
      borderRadius: BorderRadius.circular(40),
      onTap: () => onTap(),
      child: Container(
        height: 84,
        width: 84,
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
          border: Border.all(color: border, width: 2),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(skill.type == 'active' ? Icons.flash_on : Icons.circle, size: 20, color: Colors.black87),
              const SizedBox(height: 6),
              Text(
                locked ? '🔒' : 'Tier $currentTier',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _tierLocked(SkillTreeDef def, int roleLevel, int tier) {
    if (tier >= 3 && roleLevel < (def.unlockMilestones['tier3_upgrades_at'] ?? 40)) return true;
    if (tier >= 4 && roleLevel < (def.unlockMilestones['tier4_upgrades_at'] ?? 50)) return true;
    return false;
  }
}
