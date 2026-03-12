import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/app_state.dart';
import 'package:quiz_3_0_app/core/audio/audio_manager.dart';
import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/leveling.dart';
import 'package:quiz_3_0_app/core/secure_session_store.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/core/utils/energy_utils.dart'; // ADD
import 'package:quiz_3_0_app/core/utils/avatar_utils.dart';
import 'package:quiz_3_0_app/core/widgets/kumo_app_bar.dart';
import 'package:quiz_3_0_app/core/widgets/kumo_bottom_nav_bar.dart';

/// =======================
/// ROUTES (Общая схема маршрутов)
/// =======================
class AppRoutes {
  static const home = '/home';
  static const achievements = '/achievements';
  static const shop = '/shop';
  static const roleSkillTree = '/role-skill-tree';
  static const countryStats = '/country-stats';
  static const collections = '/collections';
  static const editProfile = '/create-character'; // edit-mode
}

/// =======================
/// Country defs (MVP). На ProfileScreen — “облегчённый” прогресс по странам.
/// В реальном проекте лучше получать это из Content manifest/index.
/// =======================
class CountryDef {
  final String countryId;
  final String name;
  final String flagAsset; // можно заменить на emoji или svg
  final List<String> cityIds; // 5 городов

  const CountryDef({
    required this.countryId,
    required this.name,
    required this.flagAsset,
    required this.cityIds,
  });
}

const _countriesMvp = <CountryDef>[
  CountryDef(
    countryId: 'japan',
    name: 'Япония',
    flagAsset: 'assets/ui/countries/japan.png',
    cityIds: [
      'japan_city_01',
      'japan_city_02',
      'japan_city_03',
      'japan_city_04',
      'japan_city_05'
    ],
  ),
  CountryDef(
    countryId: 'egypt',
    name: 'Египет',
    flagAsset: 'assets/ui/countries/egypt.png',
    cityIds: [
      'egypt_city_01',
      'egypt_city_02',
      'egypt_city_03',
      'egypt_city_04',
      'egypt_city_05'
    ],
  ),
  CountryDef(
    countryId: 'france',
    name: 'Франция',
    flagAsset: 'assets/ui/countries/france.png',
    cityIds: [
      'france_city_01',
      'france_city_02',
      'france_city_03',
      'france_city_04',
      'france_city_05'
    ],
  ),
  CountryDef(
    countryId: 'brazil',
    name: 'Бразилия',
    flagAsset: 'assets/ui/countries/brazil.png',
    cityIds: [
      'brazil_city_01',
      'brazil_city_02',
      'brazil_city_03',
      'brazil_city_04',
      'brazil_city_05'
    ],
  ),
  CountryDef(
    countryId: 'norway',
    name: 'Норвегия',
    flagAsset: 'assets/ui/countries/norway.png',
    cityIds: [
      'norway_city_01',
      'norway_city_02',
      'norway_city_03',
      'norway_city_04',
      'norway_city_05'
    ],
  ),
];

/// =======================
/// Deps: чтобы экран сразу учитывал взаимодействие между экранами
/// =======================
abstract class ProfileScreenDeps {
  AppState get appState;

  void back(BuildContext context);

  void openAchievements(BuildContext context);
  void openRoleSkillTree(BuildContext context);
  void openCountryStats(BuildContext context, {required String countryId});
  void openCollections(BuildContext context);

  /// Edit profile (переиспользуем CreateCharacterScreen в режиме редактирования)
  void openEditProfile(BuildContext context);
}

/// =======================
/// Local store (Session + Snapshot)
/// =======================
class LocalProfileStore {
  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();
  final SecureSessionStore _sessionStore = const SecureSessionStore();

  Future<Map<String, dynamic>> readSessionRoot() async {
    final raw = await _sessionStore.readSessionJson();
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return {};
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, dynamic>> readSnapshot() async {
    final p = await _prefs;
    final raw = p.getString(StorageKeys.profileSnapshotJson);
    if (raw == null || raw.isEmpty) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final snap = {
        'schemaVersion': 1,
        'character': {},
        'economy': {'gold': 0, 'gems': 0},
        'energy': {
          'current': 10,
          'max': 10,
          'regenRateSec': 1200,
          'lastUpdateAt': now
        },
        'progress': {'cities': {}},
        'roleProgress': {},
        'achievements': {},
      };
      await p.setString(StorageKeys.profileSnapshotJson,
          jsonEncode({'profileSnapshot': snap}));
      return Map<String, dynamic>.from(snap);
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['profileSnapshot'] is Map) {
        return Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
      }
      if (decoded is Map<String, dynamic>) return decoded;
      return {};
    } catch (_) {
      return {};
    }
  }

  Future<void> writeSnapshot(Map<String, dynamic> snapshot) async {
    final p = await _prefs;
    await p.setString(StorageKeys.profileSnapshotJson,
        jsonEncode({'profileSnapshot': snapshot}));
    if (snapshot['roleProgress'] is Map) {
      await p.setString(
        StorageKeys.roleProgressJson,
        jsonEncode(snapshot['roleProgress']),
      );
    }
  }
}

/// =======================
/// Aggregates for Profile (из progress.* по Data contracts.md)
/// =======================
class ProfileAggregates {
  final int totalPlays; // “Всего сыграно уровней”
  final int perfectLevels; // count bestStars == 3
  final double
      avgCorrectPctApprox; // приблизительно из bestCorrect (нет real avg в контракте)
  final double avgAnswerSecApprox; // приблизительно из bestTimeMs/10
  final int bestMistakeFreeSeries; // в контракте нет → показываем 0/—

  const ProfileAggregates({
    required this.totalPlays,
    required this.perfectLevels,
    required this.avgCorrectPctApprox,
    required this.avgAnswerSecApprox,
    required this.bestMistakeFreeSeries,
  });
}

class ProfileMath {
  static ProfileAggregates compute(Map<String, dynamic> snapshot) {
    final progress = snapshot['progress'];
    final stats = (snapshot['stats'] is Map)
        ? Map<String, dynamic>.from(snapshot['stats'] as Map)
        : <String, dynamic>{};
    if (progress is! Map) {
      return const ProfileAggregates(
        totalPlays: 0,
        perfectLevels: 0,
        avgCorrectPctApprox: 0,
        avgAnswerSecApprox: 0,
        bestMistakeFreeSeries: 0,
      );
    }
    final cities = progress['cities'];
    if (cities is! Map) {
      return const ProfileAggregates(
        totalPlays: 0,
        perfectLevels: 0,
        avgCorrectPctApprox: 0,
        avgAnswerSecApprox: 0,
        bestMistakeFreeSeries: 0,
      );
    }

    int plays = 0;
    int perfect = 0;

    // “avg correct” и “avg time” — только приблизительные прокси из лучших результатов.
    int countedLevelsForCorrect = 0;
    int sumBestCorrect = 0;

    int countedLevelsForTime = 0;
    int sumBestTimeMs = 0;

    for (final entry in cities.entries) {
      final city = entry.value;
      if (city is! Map) continue;
      final levels = city['levels'];
      if (levels is! Map) continue;

      for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
        final node = levels['$i'];
        if (node is! Map) continue;

        final p = (node['plays'] as num?)?.toInt() ?? 0;
        final s = (node['bestStars'] as num?)?.toInt() ?? 0;
        final c = (node['bestCorrect'] as num?)?.toInt() ?? 0;
        final t = (node['bestTimeMs'] as num?)?.toInt();

        plays += p;
        if (s == 3) perfect++;

        if (p > 0) {
          // есть факт прохождения уровня, используем bestCorrect как proxy
          sumBestCorrect += c.clamp(0, 10);
          countedLevelsForCorrect++;
          if (t != null && t > 0) {
            sumBestTimeMs += t;
            countedLevelsForTime++;
          }
        }
      }
    }

    final totalAnswers = (stats['totalAnswers'] as num?)?.toInt() ?? 0;
    final totalCorrect = (stats['totalCorrect'] as num?)?.toInt() ?? 0;
    final totalAnswerMs = (stats['totalAnswerMs'] as num?)?.toInt() ?? 0;
    final bestStreak = (stats['bestStreak'] as num?)?.toInt() ?? 0;
    final levelsCompleted = (stats['levelsCompleted'] as num?)?.toInt();

    final avgCorrectPct = totalAnswers > 0
        ? (totalCorrect / totalAnswers) * 100.0
        : (countedLevelsForCorrect == 0
            ? 0.0
            : (sumBestCorrect / countedLevelsForCorrect) / 10.0 * 100.0);

    final avgAnswerSec = totalAnswers > 0
        ? (totalAnswerMs / totalAnswers) / 1000.0
        : (countedLevelsForTime == 0
            ? 0.0
            : (sumBestTimeMs / countedLevelsForTime) / 10.0 / 1000.0);

    final totalPlays = (levelsCompleted != null && levelsCompleted > 0)
        ? levelsCompleted
        : plays;

    return ProfileAggregates(
      totalPlays: totalPlays,
      perfectLevels: perfect,
      avgCorrectPctApprox: avgCorrectPct,
      avgAnswerSecApprox: avgAnswerSec,
      bestMistakeFreeSeries: bestStreak,
    );
  }

  static int countryEarnedStars(
      Map<String, dynamic> snapshot, CountryDef country) {
    final progress = snapshot['progress'];
    if (progress is! Map) return 0;
    final cities = progress['cities'];
    if (cities is! Map) return 0;

    int sum = 0;
    for (final cityId in country.cityIds) {
      final city = cities[cityId];
      if (city is! Map) continue;
      final levels = city['levels'];
      if (levels is! Map) continue;
      for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
        final node = levels['$i'];
        if (node is Map) sum += ((node['bestStars'] as num?)?.toInt() ?? 0);
      }
    }
    return sum;
  }

  // FIX #9: achievements are stored flat: snap['achievements'][achievementId] = {status: ...}
  static int achievementsUnlockedCount(Map<String, dynamic> snapshot) {
    final ach = snapshot['achievements'];
    if (ach is! Map) return 0;

    int count = 0;
    for (final entry in ach.entries) {
      final node = entry.value;
      if (node is! Map) continue;
      final status = node['status'];
      if (status == 'unlocked' || status == 'claimed') count++;
    }
    return count;
  }
}

/// =======================
/// UI
/// =======================
class ProfileScreen extends StatefulWidget {
  final ProfileScreenDeps deps;

  const ProfileScreen({super.key, required this.deps});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const List<String> _roleIds = <String>[
    'explorer',
    'scientist',
    'adventurer',
    'time_traveler',
  ];
  final _store = LocalProfileStore();

  Map<String, dynamic>? _snapshot;
  Map<String, dynamic>? _sessionRoot;
  Map<String, double> _countryPct = const <String, double>{};

  @override
  void initState() {
    super.initState();
    AudioManager.instance.playBgm(Bgm.home);
    _load();
  }

  Future<void> _load() async {
    final snap = await _store.readSnapshot();
    final sess = await _store.readSessionRoot();
    final prefs = await SharedPreferences.getInstance();
    final countryPct = <String, double>{};
    for (final country in _countriesMvp) {
      double? pct;
      final raw = prefs.getString('progress.${country.countryId}');
      if (raw != null && raw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            pct = _countryPctFromLegacyProgress(decoded);
          }
        } catch (_) {
          // ignore broken payload
        }
      }
      pct ??= _countryPctFromSnapshot(
        snapshot: snap,
        countryId: country.countryId,
        cityIds: country.cityIds,
      );
      if (pct != null) {
        countryPct[country.countryId] = pct;
      }
    }
    if (!mounted) return;
    setState(() {
      _snapshot = snap;
      _sessionRoot = sess;
      _countryPct = countryPct;
    });
  }

  double _countryPctFromLegacyProgress(Map decoded) {
    if (decoded['cities'] is! Map) return 0.0;
    final cities = Map<String, dynamic>.from(decoded['cities'] as Map);
    int stars = 0;
    for (int i = 1; i <= GameConfig.citiesPerCountry; i++) {
      final city = cities['city_$i'];
      if (city is! Map || city['levels'] is! Map) continue;
      final levels = Map<String, dynamic>.from(city['levels'] as Map);
      for (int l = 1; l <= GameConfig.levelsPerCity; l++) {
        final node = levels['$l'];
        final best =
            (node is Map) ? ((node['bestStars'] as num?)?.toInt() ?? 0) : 0;
        stars += best;
      }
    }
    final maxStars = GameConfig.citiesPerCountry *
        GameConfig.levelsPerCity *
        GameConfig.maxStarsPerLevel;
    if (maxStars <= 0) return 0.0;
    return ((stars / maxStars) * 100).clamp(0.0, 100.0);
  }

  double? _countryPctFromSnapshot({
    required Map<String, dynamic> snapshot,
    required String countryId,
    required List<String> cityIds,
  }) {
    final progress = snapshot['progress'];
    if (progress is! Map || progress['cities'] is! Map) return null;
    final cities = Map<String, dynamic>.from(progress['cities'] as Map);

    final candidateKeys = <String>{...cityIds};
    // Legacy fallback: some older snapshots used shared city_1..city_5 ids.
    if (countryId == 'japan') {
      for (int i = 1; i <= GameConfig.citiesPerCountry; i++) {
        candidateKeys.add('city_$i');
      }
    }

    int stars = 0;
    int seenCities = 0;
    for (final cityKey in candidateKeys) {
      final city = cities[cityKey];
      if (city is! Map || city['levels'] is! Map) continue;
      seenCities++;
      final levels = Map<String, dynamic>.from(city['levels'] as Map);
      for (int l = 1; l <= GameConfig.levelsPerCity; l++) {
        final node = levels['$l'];
        final best =
            (node is Map) ? ((node['bestStars'] as num?)?.toInt() ?? 0) : 0;
        stars += best.clamp(0, GameConfig.maxStarsPerLevel);
      }
    }
    if (seenCities == 0) return null;

    final maxStars = GameConfig.citiesPerCountry *
        GameConfig.levelsPerCity *
        GameConfig.maxStarsPerLevel;
    if (maxStars <= 0) return 0.0;
    return ((stars / maxStars) * 100).clamp(0.0, 100.0);
  }

  bool _isGuest(Map<String, dynamic> sessionRoot) {
    final session = sessionRoot['session'];
    if (session is! Map) return false;
    final t = session['accountType'];
    return t == 'guest';
  }

  String _roleTitle(String roleId) {
    switch (roleId) {
      case 'explorer':
        return 'Исследователь';
      case 'scientist':
      case 'scholar':
        return 'Учёный';
      case 'adventurer':
      case 'strategist':
        return 'Авантюрист';
      case 'time_traveler':
        return 'Путешественник во времени';
      default:
        return 'Роль';
    }
  }

  String _roleOneLineDesc(String roleId) {
    switch (roleId) {
      case 'explorer':
        return 'Комфортный темп и стабильный прогресс.';
      case 'scientist':
      case 'scholar':
        return 'Точность и бонусы за серии правильных.';
      case 'adventurer':
      case 'strategist':
        return 'Риск/награда, высокий потолок мастерства.';
      case 'time_traveler':
        return 'Нестандартные бонусы и вариативность.';
      default:
        return 'Описание роли.';
    }
  }

  String _roleIconAsset(String roleId) => 'assets/roles/$roleId.png';

  Future<void> _resetProgress() async {
    if (_snapshot == null) return;
    final snap = Map<String, dynamic>.from(_snapshot!);
    snap['progress'] = {'cities': {}};
    snap['stats'] = {};
    snap['achievements'] = {};
    snap['roleProgress'] = {};
    await _store.writeSnapshot(snap);
    if (!mounted) return;
    setState(() => _snapshot = snap);
  }

  Future<void> _levelUp() async {
    if (_snapshot == null) return;
    final snap = Map<String, dynamic>.from(_snapshot!);
    final totalXp = (snap['xp'] as num?)?.toInt() ?? 0;
    final oldLevel = (snap['playerLevel'] as num?)?.toInt() ?? 1;
    int? xpToNext = (snap['xpToNext'] as num?)?.toInt();
    if (xpToNext == null || xpToNext <= 0) {
      final prog = Leveling.computeFromTotalXp(totalXp);
      xpToNext = prog.xpToNext > 0 ? prog.xpToNext : 100;
    }
    final nextTotal = totalXp + xpToNext;
    final prog = Leveling.computeFromTotalXp(nextTotal);
    snap['xp'] = nextTotal;
    snap['playerLevel'] = prog.level;
    snap['xpInLevel'] = prog.xpInLevel;
    snap['xpToNext'] = prog.xpToNext;

    // XP -> role sync: +1 skill point за каждый полученный уровень и sync roleLevel.
    final levelsGained = (prog.level - oldLevel).clamp(0, 999);
    final rp = _ensureRoleProgress(snap);
    final activeRoleId = rp['activeRoleId'] as String;
    final roles = Map<String, dynamic>.from(rp['roles'] as Map);
    final active = (roles[activeRoleId] is Map)
        ? Map<String, dynamic>.from(roles[activeRoleId] as Map)
        : <String, dynamic>{};
    final pts = (active['skillPoints'] as num?)?.toInt() ?? 0;
    final roleLevel = (active['roleLevel'] as num?)?.toInt() ?? 1;
    active['skillPoints'] = pts + levelsGained;
    active['roleLevel'] = roleLevel < prog.level ? prog.level : roleLevel;
    roles[activeRoleId] = active;
    rp['roles'] = roles;
    snap['roleProgress'] = rp;
    await _saveAndRefresh(snap);
  }

  Map<String, dynamic> _ensureRoleProgress(Map<String, dynamic> snap) {
    final rp = (snap['roleProgress'] is Map)
        ? Map<String, dynamic>.from(snap['roleProgress'] as Map)
        : <String, dynamic>{};
    final roles = (rp['roles'] is Map)
        ? Map<String, dynamic>.from(rp['roles'] as Map)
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
    var activeRoleId = rp['activeRoleId'] as String?;
    if (activeRoleId == null || !roles.containsKey(activeRoleId)) {
      final character = (snap['character'] is Map)
          ? Map<String, dynamic>.from(snap['character'] as Map)
          : <String, dynamic>{};
      final fromCharacter = character['roleId'] as String?;
      activeRoleId =
          roles.containsKey(fromCharacter) ? fromCharacter : _roleIds.first;
    }
    rp['activeRoleId'] = activeRoleId;
    rp['roles'] = roles;
    snap['roleProgress'] = rp;
    return rp;
  }

  Future<void> _saveAndRefresh(Map<String, dynamic> snap) async {
    await _store.writeSnapshot(snap);
    if (!mounted) return;
    setState(() => _snapshot = snap);
  }

  @override
  Widget build(BuildContext context) {
    if (_snapshot == null || _sessionRoot == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0E0F12),
        body: SafeArea(
            child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }

    final snap = _snapshot!;
    final sessRoot = _sessionRoot!;

    final isGuest = _isGuest(sessRoot);
    final session = (sessRoot['session'] is Map)
        ? Map<String, dynamic>.from(sessRoot['session'] as Map)
        : <String, dynamic>{};
    final guestId = session['guestLocalId'] as String?;

    final character = (snap['character'] is Map)
        ? Map<String, dynamic>.from(snap['character'] as Map)
        : <String, dynamic>{};
    final economy = (snap['economy'] is Map)
        ? Map<String, dynamic>.from(snap['economy'] as Map)
        : <String, dynamic>{};
    final energyRaw = (snap['energy'] is Map)
        ? Map<String, dynamic>.from(snap['energy'] as Map)
        : <String, dynamic>{};

    // NEW: identity fields
    final name = (character['name'] as String?) ?? 'Игрок';
    final avatarId = character['avatarId'] as String?;
    final roleId = (character['roleId'] as String?) ?? 'explorer';

    // NEW: rank/level/xp
    final rank = (snap['rank'] as String?) ?? 'Rookie';
    final playerLevel = (snap['playerLevel'] as num?)?.toInt() ?? 1;
    final totalXp = (snap['xp'] as num?)?.toInt() ?? 0;
    int? xpInLevel = (snap['xpInLevel'] as num?)?.toInt();
    int? xpToNext = (snap['xpToNext'] as num?)?.toInt();
    if (xpInLevel == null || xpToNext == null) {
      final prog = Leveling.computeFromTotalXp(totalXp);
      xpInLevel = prog.xpInLevel;
      xpToNext = prog.xpToNext;
    }
    final xpInLevelVal = xpInLevel;
    final xpToNextVal = xpToNext;
    final xpProgress =
        xpToNextVal > 0 ? (xpInLevelVal / xpToNextVal).clamp(0.0, 1.0) : 1.0;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final energy = EnergyUtils.recompute(energyRaw, nowMs);
    final energyCur = (energy['current'] as num?)?.toInt() ?? 0;
    final energyMax = (energy['max'] as num?)?.toInt() ?? 10;

    final gold = (economy['gold'] as num?)?.toInt() ?? 0;
    final gems = (economy['gems'] as num?)?.toInt() ?? 0;

    final aggr = ProfileMath.compute(snap);
    final achievementsCount = ProfileMath.achievementsUnlockedCount(snap);

    // role progress
    final roleProgress = (snap['roleProgress'] is Map)
        ? Map<String, dynamic>.from(snap['roleProgress'] as Map)
        : <String, dynamic>{};
    final activeRoleId = (roleProgress['activeRoleId'] as String?) ?? roleId;
    final roles = (roleProgress['roles'] is Map)
        ? Map<String, dynamic>.from(roleProgress['roles'] as Map)
        : <String, dynamic>{};
    final activeRole = (roles[activeRoleId] is Map)
        ? Map<String, dynamic>.from(roles[activeRoleId] as Map)
        : <String, dynamic>{};
    final roleLevel = (activeRole['roleLevel'] as num?)?.toInt() ?? 1;
    final skillPoints = (activeRole['skillPoints'] as num?)?.toInt() ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      extendBodyBehindAppBar: true,
      extendBody: true,
      appBar: KumoAppBar(
        title: 'Профиль',
        trailing: IconButton(
          onPressed: () => widget.deps.openEditProfile(context),
          icon: const Icon(Icons.edit, color: Colors.white70),
          tooltip: 'Редактировать',
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: KumoBottomNavBar(
          currentIndex: 2,
          onTap: (index) {
            switch (index) {
              case 0:
                Navigator.of(context)
                    .pushNamedAndRemoveUntil(AppRoutes.home, (r) => false);
                return;
              case 1:
                Navigator.of(context).pushNamedAndRemoveUntil(
                  AppRoutes.achievements,
                  (r) => false,
                );
                return;
              case 2:
                return;
              case 3:
                Navigator.of(context).pushNamedAndRemoveUntil(
                  AppRoutes.shop,
                  (r) => false,
                );
                return;
            }
          },
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              'assets/bg/home/home.png',
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          Positioned.fill(
            child: Container(color: const Color(0xFF111522).withOpacity(0.58)),
          ),
          Builder(
            builder: (context) {
              final topInset =
                  MediaQuery.of(context).padding.top + kToolbarHeight + 12;
              return CustomScrollView(
                physics: const ClampingScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(16, topInset, 16, 22),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate(
                        [
                          // 1) Header identity
                          _LevelTotem(
                            avatarAsset: avatarId != null
                                ? AvatarUtils.assetPath(avatarId, roleId)
                                : null,
                            level: playerLevel,
                            rank: rank,
                            xpInLevel: xpInLevelVal,
                            xpToNext: xpToNextVal,
                            progress: xpProgress,
                            playerName: name,
                            accountLine: isGuest
                                ? 'Гость${guestId != null ? ' • $guestId' : ''}'
                                : 'Аккаунт',
                          ),

                          const SizedBox(height: 12),

                          // 2) Resources (informational only)
                          _Card(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _ResPill(
                                    asset: 'assets/ui/icons/gold.png',
                                    value: '$gold',
                                    label: 'Gold'),
                                _ResPill(
                                    asset: 'assets/ui/icons/diamond.png',
                                    value: '$gems',
                                    label: 'Gems'),
                                _ResPill(
                                    asset: 'assets/ui/icons/energy.png',
                                    value: '$energyCur/$energyMax',
                                    label: 'Energy'),
                              ],
                            ),
                          ),

                          const SizedBox(height: 12),

                          // 3) “Как я играю”
                          _SectionTitle('Как я играю'),
                          const SizedBox(height: 8),
                          _Card(
                            child: Column(
                              children: [
                                _StatRow(
                                    label: 'Всего сыграно уровней',
                                    value: '${aggr.totalPlays}'),
                                _StatRow(
                                  label: 'Средний % правильных',
                                  value: aggr.totalPlays == 0
                                      ? '—'
                                      : '${aggr.avgCorrectPctApprox.toStringAsFixed(0)}%',
                                  hint: null,
                                ),
                                _StatRow(
                                  label: 'Лучшая серия без ошибок',
                                  value: aggr.bestMistakeFreeSeries == 0
                                      ? '—'
                                      : '${aggr.bestMistakeFreeSeries}',
                                  hint: null,
                                ),
                                _StatRow(
                                  label: 'Среднее время ответа',
                                  value: aggr.totalPlays == 0
                                      ? '—'
                                      : '${aggr.avgAnswerSecApprox.toStringAsFixed(1)}s',
                                  hint: null,
                                ),
                                _StatRow(
                                    label: 'Идеальных уровней (3★)',
                                    value: '${aggr.perfectLevels}'),
                              ],
                            ),
                          ),

                          const SizedBox(height: 12),

                          // 4) “Моя роль”
                          _SectionTitle('Моя роль'),
                          const SizedBox(height: 8),
                          _Card(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Image.asset(
                                      _roleIconAsset(activeRoleId),
                                      width: 34,
                                      height: 34,
                                      errorBuilder: (_, __, ___) => const Icon(
                                          Icons.auto_awesome,
                                          color: Colors.white70,
                                          size: 26),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _roleTitle(activeRoleId),
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w900),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            _roleOneLineDesc(activeRoleId),
                                            style: const TextStyle(
                                                color: Colors.white70,
                                                fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                    ),
                                    _PillText(text: 'Role Lv $roleLevel'),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    _PillText(
                                        text: 'Очки навыков: $skillPoints'),
                                    const Spacer(),
                                    _PrimarySmallButton(
                                      text: 'Навыки роли',
                                      onTap: () {
                                        // Role skill tree screen.md: запрещён во время Quiz
                                        if (widget.deps.appState ==
                                                AppState.quizActive ||
                                            widget.deps.appState ==
                                                AppState.results) {
                                          _snack(context,
                                              'Недоступно во время квиза');
                                          return;
                                        }
                                        widget.deps.openRoleSkillTree(context);
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 12),

                          // 5) Прогресс по странам (облегчённый)
                          _SectionTitle('Прогресс по странам'),
                          const SizedBox(height: 8),
                          _Card(
                            child: Column(
                              children: _countriesMvp.map((c) {
                                final pct = _countryPct[c.countryId] ?? 0.0;

                                return _CountryRow(
                                  flagAsset: c.flagAsset,
                                  title: c.name,
                                  pct: pct,
                                  onTap: () => widget.deps.openCountryStats(
                                      context,
                                      countryId: c.countryId),
                                );
                              }).toList(),
                            ),
                          ),

                          const SizedBox(height: 12),

                          // 6) Коллекции (мета)
                          _SectionTitle('Коллекции'),
                          const SizedBox(height: 8),
                          _Card(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: const [
                                      Text('Карточек получено',
                                          style: TextStyle(
                                              color: Colors.white70,
                                              fontWeight: FontWeight.w800)),
                                      SizedBox(height: 4),
                                      Text('—',
                                          style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w900,
                                              fontSize: 18)),
                                      SizedBox(height: 2),
                                      Text(
                                          'данные появятся после добавления коллекций',
                                          style: TextStyle(
                                              color: Colors.white54,
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12)),
                                    ],
                                  ),
                                ),
                                _SecondarySmallButton(
                                  text: 'Показать всё',
                                  onTap: () =>
                                      widget.deps.openCollections(context),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 12),

                          // 7) Достижения (только строка)
                          _SectionTitle('Достижения'),
                          const SizedBox(height: 8),
                          _Card(
                            child: InkWell(
                              onTap: () =>
                                  widget.deps.openAchievements(context),
                              borderRadius: BorderRadius.circular(22),
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                child: Row(
                                  children: [
                                    const Icon(Icons.emoji_events,
                                        color: Colors.white70),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        'Получено достижений: $achievementsCount',
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900),
                                      ),
                                    ),
                                    const SizedBox.shrink(),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(height: 12),

                          // 8) Тех. кнопки
                          _SectionTitle('Отладка'),
                          const SizedBox(height: 8),
                          _Card(
                            child: Row(
                              children: [
                                Expanded(
                                  child: _PrimarySmallButton(
                                    text: 'Повысить уровень',
                                    onTap: _levelUp,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _SecondarySmallButton(
                                    text: 'Сбросить прогресс',
                                    onTap: _resetProgress,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 14),

                          // 9) Footer (ID / версия)
                          _Footer(
                            lines: [
                              if (isGuest && guestId != null)
                                'Guest ID: $guestId',
                              'Local profile: ${session['localProfileId'] ?? '—'}',
                              'Client: 2.0 (MVP)',
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  static void _snack(BuildContext c, String text) {
    ScaffoldMessenger.of(c).hideCurrentSnackBar();
    ScaffoldMessenger.of(c).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }
}

/// =======================
/// UI components
/// =======================
class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      decoration: BoxDecoration(
        color: const Color(0xFF151822),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x22FFFFFF)),
        boxShadow: const [
          BoxShadow(
              blurRadius: 18, offset: Offset(0, 10), color: Color(0x66000000)),
        ],
      ),
      child: child,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(text,
        style: const TextStyle(
            color: Colors.white70, fontWeight: FontWeight.w900));
  }
}

class _LevelTotem extends StatelessWidget {
  final String? avatarAsset;
  final int level;
  final String rank;
  final int xpInLevel;
  final int xpToNext;
  final double progress;
  final String playerName;
  final String accountLine;

  const _LevelTotem({
    required this.avatarAsset,
    required this.level,
    required this.rank,
    required this.xpInLevel,
    required this.xpToNext,
    required this.progress,
    required this.playerName,
    required this.accountLine,
  });

  @override
  Widget build(BuildContext context) {
    final xpLabel = '$xpInLevel/$xpToNext';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFF1A2240), Color(0xFF11162B)],
        ),
        border: Border.all(color: const Color(0x40FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 62,
                height: 62,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: const Color(0xFF0C1020),
                  border:
                      Border.all(color: const Color(0x66B9A6FF), width: 1.5),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: avatarAsset == null
                      ? const Icon(Icons.person, color: Colors.white70)
                      : Image.asset(
                          avatarAsset!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.person, color: Colors.white70),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD8E1EC),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            'Ур.$level',
                            style: const TextStyle(
                              color: Color(0xFF1F2538),
                              fontWeight: FontWeight.w900,
                              fontSize: 17,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          rank,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          playerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 24,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              alignment: Alignment.center,
              children: [
                LinearProgressIndicator(
                  value: progress,
                  minHeight: 12,
                  backgroundColor: Colors.white12,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFF9BD4FF),
                  ),
                ),
                Text(
                  xpLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                    shadows: [
                      Shadow(
                        color: Color(0xAA000000),
                        blurRadius: 6,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            accountLine,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white70,
              fontWeight: FontWeight.w700,
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }
}

class _PillText extends StatelessWidget {
  final String text;
  const _PillText({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1320),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Text(text,
          style: const TextStyle(
              color: Colors.white70, fontWeight: FontWeight.w900)),
    );
  }
}

class _ResPill extends StatelessWidget {
  final String asset;
  final String value;
  final String label;

  const _ResPill(
      {required this.asset, required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1320),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Row(
        children: [
          Image.asset(
            asset,
            width: 16,
            height: 16,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.circle, color: Colors.white70, size: 14),
          ),
          const SizedBox(width: 6),
          Text(value,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  final String label;
  final String value;
  final String? hint;

  const _StatRow({required this.label, required this.value, this.hint});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: const TextStyle(
                      color: Colors.white70, fontWeight: FontWeight.w700)),
              if (hint != null) ...[
                const SizedBox(height: 2),
                Text(hint!,
                    style: const TextStyle(
                        color: Colors.white38,
                        fontWeight: FontWeight.w700,
                        fontSize: 11)),
              ]
            ]),
          ),
          const SizedBox(width: 10),
          Text(value,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }
}

class _PrimarySmallButton extends StatelessWidget {
  final String text;
  final VoidCallback onTap;

  const _PrimarySmallButton({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(
              colors: [Color(0xFFB9A6FF), Color(0xFF7F5CFF)]),
        ),
        child: Text(text,
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w900)),
      ),
    );
  }
}

class _SecondarySmallButton extends StatelessWidget {
  final String text;
  final VoidCallback onTap;

  const _SecondarySmallButton({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: const Color(0xFF0F1320),
          border: Border.all(color: const Color(0x22FFFFFF)),
        ),
        child: Text(text,
            style: const TextStyle(
                color: Colors.white70, fontWeight: FontWeight.w900)),
      ),
    );
  }
}

class _CountryRow extends StatelessWidget {
  final String flagAsset;
  final String title;
  final double pct;
  final VoidCallback onTap;

  const _CountryRow({
    required this.flagAsset,
    required this.title,
    required this.pct,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final value = pct.clamp(0.0, 100.0);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                flagAsset,
                width: 30,
                height: 22,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  width: 30,
                  height: 22,
                  color: const Color(0xFF0F1320),
                  child:
                      const Icon(Icons.flag, color: Colors.white54, size: 14),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 8,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Stack(
                        children: [
                          Container(color: const Color(0xFF0F1320)),
                          FractionallySizedBox(
                            widthFactor: value / 100.0,
                            child: Container(color: const Color(0xFF7F5CFF)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text('${value.toStringAsFixed(0)}%',
                style: const TextStyle(
                    color: Colors.white70, fontWeight: FontWeight.w900)),
          ],
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  final List<String> lines;
  const _Footer({required this.lines});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: lines
          .map((l) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(l,
                    style: const TextStyle(
                        color: Colors.white38,
                        fontWeight: FontWeight.w700,
                        fontSize: 12)),
              ))
          .toList(),
    );
  }
}

class _MiniAvatar extends StatelessWidget {
  final String assetPath;
  final bool selected;
  final VoidCallback onTap;

  const _MiniAvatar({
    required this.assetPath,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final border = selected ? const Color(0xFFB9A6FF) : const Color(0x22FFFFFF);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 58,
        height: 58,
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: selected ? 1.6 : 1),
          color: const Color(0xFF0F1320),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Image.asset(
            assetPath,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) {
              assert(() {
                debugPrint('Missing avatar asset: $assetPath');
                return true;
              }());
              return const Center(
                child: Icon(Icons.person, color: Colors.white70),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  final String text;
  final bool enabled;
  final VoidCallback onTap;

  const _PrimaryButton(
      {required this.text, required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: enabled ? 1 : 0.45,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
                colors: [Color(0xFFB9A6FF), Color(0xFF7F5CFF)]),
            boxShadow: const [
              BoxShadow(
                  blurRadius: 18,
                  offset: Offset(0, 10),
                  color: Color(0x33000000)),
            ],
          ),
          child: Center(
            child: Text(
              text,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 16),
            ),
          ),
        ),
      ),
    );
  }
}
