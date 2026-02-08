import 'dart:convert';
import 'dart:ui';
import 'package:flutter/foundation.dart'; // +++ ADD (для debugPrint/assert)
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/leveling.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
/// =======================
/// ROUTES (см. "Общая схема маршрутов")
/// =======================
class AppRoutes {
  static const settings = '/settings';
  static const shop = '/shop';
  static const achievements = '/achievements';
  static const profile = '/profile';
  static const city = '/city'; // следующий экран: список городов/категорий
}

/// =======================
/// Content (MVP) — можно заменить на ваш AssetsIndex/manifest
/// =======================
class CountryDef {
  final String countryId;
  final String name;
  final String artAsset;     // большой арт карточки
  final String heroTag;      // Hero tag
  final List<String> cityIds; // 5 городов * 5 уровней = 25

  const CountryDef({
    required this.countryId,
    required this.name,
    required this.artAsset,
    required this.heroTag,
    required this.cityIds,
  });
}

const _countriesMvp = <CountryDef>[
  CountryDef(
    countryId: 'japan',
    name: 'Япония',
    artAsset: 'assets/ui/countries/japan.png', // FIX: было japan_card.png
    heroTag: 'countryHero_japan',
    cityIds: ['japan_tokyo_1', 'japan_kyoto_2', 'japan_sapporo_3', 'japan_osaka', 'japan_hiroshima_5'],
  ),
  CountryDef(
    countryId: 'egypt',
    name: 'Египет',
    artAsset: 'assets/ui/countries/egypt.png', // FIX: было egypt_card.png
    heroTag: 'countryHero_egypt',
    cityIds: ['egypt_city_01', 'egypt_city_02', 'egypt_city_03', 'egypt_city_04', 'egypt_city_05'],
  ),
  CountryDef(
    countryId: 'france',
    name: 'Франция',
    artAsset: 'assets/ui/countries/france.png', // FIX: было france_card.png
    heroTag: 'countryHero_france',
    cityIds: ['france_city_01', 'france_city_02', 'france_city_03', 'france_city_04', 'france_city_05'],
  ),
  CountryDef(
    countryId: 'brazil',
    name: 'Бразилия',
    artAsset: 'assets/ui/countries/brazil.png', // FIX: было brazil_card.png
    heroTag: 'countryHero_brazil',
    cityIds: ['brazil_city_01', 'brazil_city_02', 'brazil_city_03', 'brazil_city_04', 'brazil_city_05'],
  ),
  CountryDef(
    countryId: 'norway',
    name: 'Норвегия',
    artAsset: 'assets/ui/countries/norway.png', // FIX: было norway_card.png
    heroTag: 'countryHero_norway',
    cityIds: ['norway_city_01', 'norway_city_02', 'norway_city_03', 'norway_city_04', 'norway_city_05'],
  ),
];

/// =======================
/// Next screen args (Home -> CityScreen)
/// =======================
class CityScreenArgs {
  final String countryId;
  final String countryName;
  final String countryArtAsset; // background for City screen
  final String headerArtAsset; // hero image from selected card
  final String heroTag;

  // NEW: чтобы CityScreen мог строить 5 карточек городов и считать прогресс/анлок по их id
  final List<String> cityIds;

  const CityScreenArgs({
    required this.countryId,
    required this.countryName,
    required this.countryArtAsset,
    required this.headerArtAsset,
    required this.heroTag,
    this.cityIds = const [],
  });
}

/// =======================
/// DEPS: чтобы Home сразу учитывал взаимодействия между экранами
/// =======================
abstract class HomeScreenDeps {
  void openSettings(BuildContext context);
  void openShop(BuildContext context, {String? focusTab}); // focusTab: gold|gems|energy
  void openAchievements(BuildContext context);
  void openProfile(BuildContext context);

  void openCityScreen(BuildContext context, CityScreenArgs args);
}

/// =======================
/// Local snapshot store (Data contracts.md + SyncPolicy_LocalOnly.md)
/// =======================
class LocalSnapshotStore {
  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<Map<String, dynamic>> readSnapshot() async {
    final p = await _prefs;
    final raw = p.getString(StorageKeys.profileSnapshotJson);
    if (raw == null || raw.isEmpty) {
      // минимальный snapshot (как в docs)
      final now = DateTime.now().millisecondsSinceEpoch;
      final snap = {
        'schemaVersion': 1,
        'character': {},
        'economy': {'gold': 0, 'gems': 0},
        'energy': {'current': 10, 'max': 10, 'regenRateSec': 1200, 'lastUpdateAt': now},
        'progress': {'cities': {}},
        'roleProgress': {},
        'achievements': {},
      };
      await p.setString(StorageKeys.profileSnapshotJson, jsonEncode({'profileSnapshot': snap}));
      return Map<String, dynamic>.from(snap);
    }

    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['profileSnapshot'] is Map) {
      return Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
    }
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{};
  }

  Map<String, dynamic> recomputeEnergy(Map<String, dynamic> energy, int nowMs) {
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final max = (energy['max'] as num?)?.toInt() ?? 10;
    final regenRateSec = (energy['regenRateSec'] as num?)?.toInt() ?? 1200;
    final lastUpdateAt = (energy['lastUpdateAt'] as num?)?.toInt() ?? nowMs;

    if (cur >= max) {
      return {'current': cur, 'max': max, 'regenRateSec': regenRateSec, 'lastUpdateAt': lastUpdateAt};
    }

    final elapsedSec = ((nowMs - lastUpdateAt) / 1000).floor();
    if (elapsedSec <= 0) {
      return {'current': cur, 'max': max, 'regenRateSec': regenRateSec, 'lastUpdateAt': lastUpdateAt};
    }

    final gained = elapsedSec ~/ regenRateSec;
    if (gained <= 0) {
      return {'current': cur, 'max': max, 'regenRateSec': regenRateSec, 'lastUpdateAt': lastUpdateAt};
    }

    final newCur = (cur + gained).clamp(0, max);
    final usedSec = gained * regenRateSec;
    final newLast = lastUpdateAt + usedSec * 1000;

    return {'current': newCur, 'max': max, 'regenRateSec': regenRateSec, 'lastUpdateAt': newLast};
  }

  int energyRemainingSec(Map<String, dynamic> energy, int nowMs) {
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final max = (energy['max'] as num?)?.toInt() ?? 10;
    final regenRateSec = (energy['regenRateSec'] as num?)?.toInt() ?? 1200;
    final lastUpdateAt = (energy['lastUpdateAt'] as num?)?.toInt() ?? nowMs;
    if (cur >= max) return 0;
    final elapsedSec = ((nowMs - lastUpdateAt) / 1000).floor();
    final into = elapsedSec % regenRateSec;
    return (regenRateSec - into).clamp(0, regenRateSec);
  }

  /// progress.cities[cityId].levels["1".."5"].bestStars
  int cityEarnedStars(Map<String, dynamic> snapshot, String cityId) {
    final progress = snapshot['progress'];
    if (progress is! Map) return 0;
    final cities = progress['cities'];
    if (cities is! Map) return 0;
    final city = cities[cityId];
    if (city is! Map) return 0;
    final levels = city['levels'];
    if (levels is! Map) return 0;

    int sum = 0;
    for (int i = 1; i <= 5; i++) {
      final node = levels['$i'];
      if (node is Map) {
        sum += ((node['bestStars'] as num?)?.toInt() ?? 0);
      }
    }
    return sum;
  }

  /// Для лока следующей страны: все уровни всех городов >= 1★
  bool countryMeetsUnlockRule(Map<String, dynamic> snapshot, CountryDef country) {
    final progress = snapshot['progress'];
    if (progress is! Map) return false;
    final cities = progress['cities'];
    if (cities is! Map) return false;

    for (final cityId in country.cityIds) {
      final city = cities[cityId];
      if (city is! Map) return false;
      final levels = city['levels'];
      if (levels is! Map) return false;
      for (int i = 1; i <= 5; i++) {
        final node = levels['$i'];
        final s = (node is Map) ? ((node['bestStars'] as num?)?.toInt() ?? 0) : 0;
        if (s < 1) return false;
      }
    }
    return true;
  }

    /// earnedStarsCountry = Σ bestStars(level) по всем 25 уровням
  int countryEarnedStars(Map<String, dynamic> snapshot, CountryDef country) {
    int sum = 0;
    for (final cityId in country.cityIds) {
      sum += cityEarnedStars(snapshot, cityId);
    }
    return sum;
  }
}

/// =======================
/// HomeScreen
/// =======================
class HomeScreen extends StatefulWidget {
  final HomeScreenDeps deps;

  const HomeScreen({super.key, required this.deps});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

// FIX: даём QuizApp navigatorObserver, чтобы Home мог обновлять snapshot при возврате с других экранов
final RouteObserver<PageRoute<dynamic>> routeObserver = RouteObserver<PageRoute<dynamic>>();

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin, RouteAware {
  final _store = LocalSnapshotStore();

  Map<String, dynamic>? _snapshot;
  bool _loading = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final r = ModalRoute.of(context);
    if (r is PageRoute) {
      routeObserver.subscribe(this, r);
    }
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPopNext() {
    // вернулись на Home (из Level/Shop/Settings) -> перечитать snapshot (энергия/валюта)
    _load();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final snap = await _store.readSnapshot();
    if (!mounted) return;
    setState(() {
      _snapshot = snap;
      _loading = false;
    });
  }

  /// Правило: открыта только первая, следующая — только если предыдущая полностью meetsUnlockRule
  bool _isCountryUnlocked(int index, Map<String, dynamic> snapshot) {
    if (index == 0) return true;
    final prev = _countriesMvp[index - 1];
    return _store.countryMeetsUnlockRule(snapshot, prev);
  }

  void _tapCountry(CountryDef c, bool unlocked) {
    if (!unlocked) {
      _snack('Открой предыдущую страну: пройди все уровни минимум на 1★');
      return;
    }
    widget.deps.openCityScreen(
      context,
      CityScreenArgs(
        countryId: c.countryId,
        countryName: c.name,
        countryArtAsset: _cityHeaderAssetForCountry(c.countryId),
        headerArtAsset: c.artAsset,
        heroTag: c.heroTag,
        cityIds: c.cityIds, // NEW
      ),
    );
  }

  String _cityHeaderAssetForCountry(String countryId) {
    return 'assets/bg/cities/cities_$countryId.png';
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _snapshot == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0E0F12),
        body: SafeArea(child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }

    final snap = _snapshot!;
    final now = DateTime.now().millisecondsSinceEpoch;

    final character = (snap['character'] is Map) ? Map<String, dynamic>.from(snap['character'] as Map) : <String, dynamic>{};
    final economy = (snap['economy'] is Map) ? Map<String, dynamic>.from(snap['economy'] as Map) : <String, dynamic>{};

    final energyRaw = (snap['energy'] is Map) ? Map<String, dynamic>.from(snap['energy'] as Map) : <String, dynamic>{};
    final energy = _store.recomputeEnergy(energyRaw, now);
    final energyCur = (energy['current'] as num?)?.toInt() ?? 0;
    final energyMax = (energy['max'] as num?)?.toInt() ?? 10;
    final energyRemain = _store.energyRemainingSec(energy, now);

    final gold = (economy['gold'] as num?)?.toInt() ?? 0;
    final gems = (economy['gems'] as num?)?.toInt() ?? 0;

    // playerLevel/rank: в доке есть, но в snapshot может не быть — fallback
    final playerLevel = (snap['playerLevel'] as num?)?.toInt() ?? 1;
    final rank = (snap['rank'] as String?) ?? 'Rookie';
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
    final xpProgress = xpToNextVal > 0 ? (xpInLevelVal / xpToNextVal).clamp(0.0, 1.0) : 1.0;

    final avatarId = character['avatarId'] as String?;
    final name = (character['name'] as String?) ?? 'Игрок';

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      body: Stack(
        children: [
          // NEW: фон Home (если ассет не найден — увидишь debugPrint и останется цвет)
          Positioned.fill(
            child: Image.asset(
              _kHomeBgAsset,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) {
                assert(() {
                  debugPrint('Missing asset (Home BG): $_kHomeBgAsset');
                  return true;
                }());
                return const SizedBox.shrink();
              },
            ),
          ),
          // легкое затемнение, чтобы UI читался поверх фона
          Positioned.fill(
            child: Container(color: const Color(0xFF0E0F12).withOpacity(0.35)),
          ),

          CustomScrollView(
            physics: const ClampingScrollPhysics(),
            slivers: [
              // SliverAppBar: scroll-aware (как Instagram), НЕ pinned
              SliverAppBar(
                pinned: false,
                floating: true,
                snap: false,
                elevation: 0,
                backgroundColor: Colors.transparent, // FIX: иначе верх перекрывается цветом
                toolbarHeight: 150,
                automaticallyImplyLeading: false,
                flexibleSpace: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    child: _TopBar(
                      avatarAsset: avatarId != null ? 'assets/ui/avatars/$avatarId.png' : null, // FIX
                      name: name,
                      playerLevel: playerLevel,
                      rank: rank,
                      xpInLevel: xpInLevelVal,
                      xpToNext: xpToNextVal,
                      xpProgress: xpProgress,
                      gold: gold,
                      gems: gems,
                      energyCur: energyCur,
                      energyMax: energyMax,
                      energyRemainingSec: energyRemain,
                      onTapGold: () => widget.deps.openShop(context, focusTab: 'gold'),
                      onTapGems: () => widget.deps.openShop(context, focusTab: 'gems'),
                      onTapEnergy: () => widget.deps.openShop(context, focusTab: 'energy'),
                      onTapSettings: () => widget.deps.openSettings(context),
                    ),
                  ),
                ),
              ),

              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 124), // место под BottomBar
                sliver: SliverList.separated(
                  itemCount: _countriesMvp.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, i) {
                    final c = _countriesMvp[i];
                    final unlocked = _isCountryUnlocked(i, snap);

                    final earnedStars = _store.countryEarnedStars(snap, c);
                    const maxStars = 75; // 25*3
                    final pct = ((earnedStars / maxStars) * 100).floor().clamp(0, 100);
                    final completed = pct >= 100;

                    return _CountryCard(
                      heroTag: c.heroTag,
                      artAsset: c.artAsset,
                      title: c.name,
                      progressPct: pct,
                      unlocked: unlocked,
                      completed: completed,
                      onTap: () => _tapCountry(c, unlocked),
                    );
                  },
                ),
              ),
            ],
          ),

          // BottomBar (только Home)
          Positioned(
            left: 16,
            right: 16,
            bottom: 18,
            child: _BottomBar(
              onTapAchievements: () => widget.deps.openAchievements(context),
              onTapProfile: () => widget.deps.openProfile(context),
              onTapShop: () => widget.deps.openShop(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// =======================
/// TOP BAR (капсулы + settings)
/// =======================
class _TopBar extends StatelessWidget {
  final String? avatarAsset;
  final String name;
  final int playerLevel;
  final String rank;
  final int xpInLevel;
  final int xpToNext;
  final double xpProgress;
  final int gold;
  final int gems;
  final int energyCur;
  final int energyMax;
  final int energyRemainingSec;

  final VoidCallback onTapGold;
  final VoidCallback onTapGems;
  final VoidCallback onTapEnergy;
  final VoidCallback onTapSettings;

  const _TopBar({
    required this.avatarAsset,
    required this.name,
    required this.playerLevel,
    required this.rank,
    required this.xpInLevel,
    required this.xpToNext,
    required this.xpProgress,
    required this.gold,
    required this.gems,
    required this.energyCur,
    required this.energyMax,
    required this.energyRemainingSec,
    required this.onTapGold,
    required this.onTapGems,
    required this.onTapEnergy,
    required this.onTapSettings,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF111522),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x22FFFFFF)),
        boxShadow: const [
          BoxShadow(blurRadius: 16, offset: Offset(0, 8), color: Color(0x66000000)),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  child: Row(
                    children: [
                      _TopSegment(
                        onTap: onTapGems,
                        child: Row(
                          children: [
                            const _PngOrIcon(
                              asset: _kIconGems,
                              fallback: Icons.diamond,
                              size: 16,
                              color: Color(0xFFB9A6FF),
                            ),
                            const SizedBox(width: 6),
                            Text('$gems',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      _PlusChip(onTap: onTapGems),
                      const SizedBox(width: 8),
                      _TopSegment(
                        onTap: onTapGold,
                        child: Row(
                          children: [
                            const _PngOrIcon(
                              asset: _kIconGold,
                              fallback: Icons.monetization_on,
                              size: 16,
                              color: Color(0xFFFFD66B),
                            ),
                            const SizedBox(width: 6),
                            Text('$gold',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      _PlusChip(onTap: onTapGold),
                      const SizedBox(width: 8),
                      _TopSegment(
                        onTap: onTapEnergy,
                        child: Row(
                          children: [
                            const _PngOrIcon(
                              asset: _kIconEnergy,
                              fallback: Icons.bolt,
                              size: 16,
                              color: Color(0xFF7FFFD4),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '$energyCur/$energyMax',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      _PlusChip(onTap: onTapEnergy),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _TopSegment(
                onTap: onTapSettings,
                child: const _PngOrIcon(
                  asset: _kIconSettings,
                  fallback: Icons.settings,
                  size: 20,
                  color: Colors.white70,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _TopSegment(
                onTap: null,
                child: Row(
                  children: [
                    _AvatarCircle(asset: avatarAsset),
                    const SizedBox(width: 8),
                    Text(
                      name,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _TopSegment(
                onTap: null,
                child: Row(
                  children: [
                    Text('Lv $playerLevel',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
                    const SizedBox(width: 6),
                    Text(rank, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 11)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    Text(
                      xpToNext > 0 ? 'XP $xpInLevel / $xpToNext' : 'XP MAX',
                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 11),
                    ),
                    const SizedBox(height: 4),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: xpProgress,
                        minHeight: 5,
                        backgroundColor: const Color(0x22FFFFFF),
                        valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF9BD4FF)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TopSegment extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _TopSegment({required this.child, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF0F1320),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0x22FFFFFF)),
        ),
        child: child,
      ),
    );
  }
}

class _PlusChip extends StatelessWidget {
  final VoidCallback onTap;
  const _PlusChip({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: const Color(0xFF1B1F2E),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0x22FFFFFF)),
        ),
        child: const Center(
          child: Icon(Icons.add, size: 16, color: Colors.white),
        ),
      ),
    );
  }
}

class _AvatarCircle extends StatelessWidget {
  final String? asset;
  const _AvatarCircle({required this.asset});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 30,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF0F1320)),
      child: ClipOval(
        child: asset == null
            ? const Icon(Icons.person, color: Colors.white70, size: 18)
            : Image.asset(asset!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.person, color: Colors.white70, size: 18)),
      ),
    );
  }
}

// FIX: вернуть нормальное объявление класса _CountryCard (сейчас у тебя остался только конструктор/State без class)
class _CountryCard extends StatefulWidget {
  final String heroTag;
  final String artAsset;
  final String title;
  final int progressPct;
  final bool unlocked;
  final bool completed;
  final VoidCallback onTap;

  const _CountryCard({
    required this.heroTag,
    required this.artAsset,
    required this.title,
    required this.progressPct,
    required this.unlocked,
    required this.completed,
    required this.onTap,
  });

  @override
  State<_CountryCard> createState() => _CountryCardState();
}

class _CountryCardState extends State<_CountryCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(24);

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 110),
        scale: _pressed ? 0.98 : 1.0,
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            children: [
              AspectRatio(
                aspectRatio: 3.2,
                child: Hero(
                  tag: widget.heroTag,
                  flightShuttleBuilder: (context, animation, direction, fromContext, toContext) {
                    final heroChild = direction == HeroFlightDirection.push ? fromContext.widget : toContext.widget;
                    return Material(
                      type: MaterialType.transparency,
                      child: heroChild,
                    );
                  },
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Image.asset(
                      widget.artAsset,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) {
                        assert(() {
                          debugPrint('Missing asset (country card art): ${widget.artAsset}');
                          return true;
                        }());
                        return Container(color: const Color(0xFF1B1E2B));
                      },
                    ),
                  ),
                ),
              ),
                Positioned.fill(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x22000000), Color(0xAA000000)],
                      ),
                    ),
                  ),
                ),
                if (!widget.unlocked)
                  Positioned.fill(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                      child: Container(color: const Color(0x66000000)),
                    ),
                  ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                _Pill(text: '${widget.progressPct}%'),
                                const SizedBox(width: 8),
                                if (widget.completed) _Pill(text: '100% ✓'),
                                if (!widget.unlocked) ...[
                                  const SizedBox(width: 8),
                                  const _Pill(text: 'LOCKED'),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      // NEW: “кнопка” справа как PNG (если нет файла — fallback Icon)
                      widget.unlocked
                          ? const Icon(Icons.chevron_right_rounded, size: 34, color: Colors.white70)
                          : const Icon(Icons.lock, size: 26, color: Colors.white70),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;
  const _Pill({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0x33000000),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Text(text, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w900, fontSize: 12)),
    );
  }
}

/// =======================
/// BottomBar (только Home) — press-state 90–120ms
/// =======================
class _BottomBar extends StatelessWidget {
  final VoidCallback onTapAchievements;
  final VoidCallback onTapProfile;
  final VoidCallback onTapShop;

  const _BottomBar({
    required this.onTapAchievements,
    required this.onTapProfile,
    required this.onTapShop,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 70,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: const Color(0xFF111522),
        borderRadius: BorderRadius.circular(32),
        border: Border.all(color: const Color(0x22FFFFFF)),
        boxShadow: const [
          BoxShadow(blurRadius: 18, offset: Offset(0, 10), color: Color(0x66000000)),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _BarBtn(label: 'Достижения', icon: Icons.emoji_events, onTap: onTapAchievements),
          _BarBtn(label: 'Профиль', icon: Icons.person, onTap: onTapProfile),
          _BarBtn(label: 'Магазин', icon: Icons.store, onTap: onTapShop),
        ],
      ),
    );
  }
}

class _BarBtn extends StatefulWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _BarBtn({required this.label, required this.icon, required this.onTap});

  @override
  State<_BarBtn> createState() => _BarBtnState();
}

class _BarBtnState extends State<_BarBtn> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 110),
        scale: _down ? 0.92 : 1.0,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 110),
          opacity: _down ? 0.7 : 1.0,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.icon, color: Colors.white70, size: 20),
              const SizedBox(height: 4),
              Text(widget.label, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 10)),
            ],
          ),
        ),
      ),
    );
  }
}

// === FIX: реальный путь к фону ===
const String _kHomeBgAsset = 'assets/bg/home/home.png';

// Top bar icons (переименуй под свои реальные файлы)
const String _kIconSettings = 'assets/ui/icons/settings.png';
const String _kIconGold = 'assets/ui/icons/gold.png';
const String _kIconGems = 'assets/ui/icons/diamond.png';
const String _kIconEnergy = 'assets/ui/icons/energy.png';

// Country card trailing button icons (если есть)

/// =======================
/// универсальный “PNG-иконка или fallback Icon”
/// =======================
class _PngOrIcon extends StatelessWidget {
  final String asset;
  final IconData fallback;
  final double size;
  final Color? color;

  const _PngOrIcon({
    required this.asset,
    required this.fallback,
    required this.size,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) {
        assert(() {
          debugPrint('Missing asset (icon): $asset');
          return true;
        }());
        return Icon(fallback, size: size, color: color);
      },
    );
  }
}
