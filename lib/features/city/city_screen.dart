import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/app_state.dart';
import 'package:quiz_3_0_app/core/audio/audio_manager.dart';
import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/navigation/animation_routes.dart';
import 'package:quiz_3_0_app/features/home/home_screen.dart' as home;
import 'package:quiz_3_0_app/features/levels/level_screen.dart';

/// ------------------------------------------------------------
/// Route args
/// ------------------------------------------------------------
/// NOTE: локальный CityScreenArgs больше не нужен (используем home.CityScreenArgs)
// class CityScreenArgs { ... }  <-- удалить/не использовать

/// ------------------------------------------------------------
/// Progress contract (Data contracts.md #5), scoped by countryId
/// Stored key: progress.<countryId>
/// Shape:
/// {
///   "cities": {
///     "city_1": {
///       "isUnlocked": true,
///       "levels": {
///         "1": { "bestStars": 0, "bestCorrect": 0, "bestTimeMs": null, "plays": 0 },
///         ...
///       },
///       "completionPct": 0
///     },
///     ...
///   }
/// }
/// ------------------------------------------------------------
class LevelProgress {
  final int bestStars; // 0..3
  final int bestCorrect; // 0..10
  final int? bestTimeMs;
  final int plays;

  const LevelProgress({
    required this.bestStars,
    required this.bestCorrect,
    required this.bestTimeMs,
    required this.plays,
  });

  factory LevelProgress.defaults() => const LevelProgress(
      bestStars: 0, bestCorrect: 0, bestTimeMs: null, plays: 0);

  factory LevelProgress.fromJson(Map<String, dynamic> j) => LevelProgress(
        bestStars: (j['bestStars'] as num?)?.toInt() ?? 0,
        bestCorrect: (j['bestCorrect'] as num?)?.toInt() ?? 0,
        bestTimeMs: (j['bestTimeMs'] as num?)?.toInt(),
        plays: (j['plays'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'bestStars': bestStars,
        'bestCorrect': bestCorrect,
        'bestTimeMs': bestTimeMs,
        'plays': plays,
      };
}

class CityProgress {
  final bool isUnlocked;
  final Map<int, LevelProgress> levels; // 1..5
  final int completionPct; // 0..100 (rounded)

  const CityProgress({
    required this.isUnlocked,
    required this.levels,
    required this.completionPct,
  });

  factory CityProgress.defaults({required bool unlocked}) => CityProgress(
        isUnlocked: unlocked,
        levels: {
          for (int i = 1; i <= GameConfig.levelsPerCity; i++)
            i: LevelProgress.defaults(),
        },
        completionPct: 0,
      );

  factory CityProgress.fromJson(Map<String, dynamic> j) {
    final rawLevels = (j['levels'] as Map<String, dynamic>? ?? {});
    final parsed = <int, LevelProgress>{};
    for (final e in rawLevels.entries) {
      final k = int.tryParse(e.key);
      if (k == null) continue;
      parsed[k] =
          LevelProgress.fromJson((e.value as Map).cast<String, dynamic>());
    }
    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      parsed.putIfAbsent(i, () => LevelProgress.defaults());
    }

    final unlocked = j['isUnlocked'] == true;
    final pct = (j['completionPct'] as num?)?.toInt() ?? 0;

    return CityProgress(
      isUnlocked: unlocked,
      levels: parsed,
      completionPct: pct,
    );
  }

  Map<String, dynamic> toJson() => {
        'isUnlocked': isUnlocked,
        'levels': levels.map((k, v) => MapEntry(k.toString(), v.toJson())),
        'completionPct': completionPct,
      };

  CityProgress copyWith(
      {bool? isUnlocked, Map<int, LevelProgress>? levels, int? completionPct}) {
    return CityProgress(
      isUnlocked: isUnlocked ?? this.isUnlocked,
      levels: levels ?? this.levels,
      completionPct: completionPct ?? this.completionPct,
    );
  }
}

class CountryProgress {
  final Map<String, CityProgress> cities;

  const CountryProgress({required this.cities});

  factory CountryProgress.defaults() {
    return CountryProgress(cities: {
      for (int i = 1; i <= GameConfig.citiesPerCountry; i++)
        'city_$i': CityProgress.defaults(unlocked: i == 1),
    });
  }

  factory CountryProgress.fromJson(Map<String, dynamic> j) {
    final rawCities = (j['cities'] as Map<String, dynamic>? ?? {});
    final parsed = <String, CityProgress>{};

    for (final e in rawCities.entries) {
      parsed[e.key] =
          CityProgress.fromJson((e.value as Map).cast<String, dynamic>());
    }

    for (int i = 1; i <= GameConfig.citiesPerCountry; i++) {
      final id = 'city_$i';
      parsed.putIfAbsent(id, () => CityProgress.defaults(unlocked: i == 1));
    }

    return CountryProgress(cities: parsed);
  }

  Map<String, dynamic> toJson() => {
        'cities': cities.map((k, v) => MapEntry(k, v.toJson())),
      };
}

/// ------------------------------------------------------------
/// Store (LocalOnly)
/// ------------------------------------------------------------
class ProgressStore {
  final SharedPreferences prefs;
  ProgressStore(this.prefs);

  String _key(String countryId) => 'progress.$countryId';

  CountryProgress loadCountryProgress(String countryId) {
    final raw = prefs.getString(_key(countryId));
    if (raw == null || raw.trim().isEmpty) return CountryProgress.defaults();
    try {
      return CountryProgress.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return CountryProgress.defaults();
    }
  }

  Future<void> saveCountryProgress(String countryId, CountryProgress p) async {
    await prefs.setString(_key(countryId), jsonEncode(p.toJson()));
  }
}

final progressStoreProvider = FutureProvider<ProgressStore>((ref) async {
  final prefs = await SharedPreferences.getInstance();
  return ProgressStore(prefs);
});

final countryProgressProvider =
    FutureProvider.family<CountryProgress, String>((ref, countryId) async {
  final store = await ref.watch(progressStoreProvider.future);
  final loaded = store.loadCountryProgress(countryId);
  final normalized = _recomputeUnlocksAndPct(loaded);
  // сохраняем нормализованный прогресс, чтобы UI всегда был консистентным
  await store.saveCountryProgress(countryId, normalized);
  return normalized;
});

CountryProgress _recomputeUnlocksAndPct(CountryProgress input) {
  int cityStars(CityProgress c) => c.levels.values
      .fold<int>(0, (a, lp) => a + lp.bestStars)
      .clamp(0, GameConfig.levelsPerCity * GameConfig.maxStarsPerLevel);

  // FIX: ProgressRules/CityScreen.md
  // completionPct = floor(sumStars/(N*3)*100), 100% только при sumStars==maxStars
  int pctFromStars(int stars) {
    final max = GameConfig.levelsPerCity * GameConfig.maxStarsPerLevel;
    if (stars >= max) return 100;
    return ((stars / max) * 100.0).floor().clamp(0, 99);
  }

  bool allPrevLevelsHaveAtLeastOneStar(CityProgress prev) {
    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      if ((prev.levels[i]?.bestStars ?? 0) < 1) return false;
    }
    return true;
  }

  final nextCities = <String, CityProgress>{};

  for (int i = 1; i <= GameConfig.citiesPerCountry; i++) {
    final id = 'city_$i';
    final current = input.cities[id] ?? CityProgress.defaults(unlocked: i == 1);

    final stars = cityStars(current);
    final pct = pctFromStars(stars);

    final unlocked = (i == 1)
        ? true
        : allPrevLevelsHaveAtLeastOneStar(
            input.cities['city_${i - 1}'] ??
                CityProgress.defaults(unlocked: true),
          );

    nextCities[id] = current.copyWith(
      isUnlocked: unlocked,
      completionPct: pct,
    );
  }

  return CountryProgress(cities: nextCities);
}

/// ------------------------------------------------------------
/// Screen
/// ------------------------------------------------------------
class CityScreen extends ConsumerWidget {
  const CityScreen({super.key});

  static const routeName = '/city';

  home.CityScreenArgs? _parseArgs(Object? raw) {
    if (raw is home.CityScreenArgs) return raw;
    if (raw is Map) {
      final m = raw.cast<String, dynamic>();
      final countryId = m['countryId'] as String?;
      final countryName = m['countryName'] as String?;
      final countryArtAsset = m['countryArtAsset'] as String?;
      final heroTag = m['heroTag'] as String?;
      final cityIdsRaw = m['cityIds'];

      if (countryId == null ||
          countryName == null ||
          countryArtAsset == null ||
          heroTag == null) return null;

      final headerArtAsset =
          (m['headerArtAsset'] as String?) ?? countryArtAsset;
      final cityIds = cityIdsRaw is List
          ? cityIdsRaw.map((e) => e.toString()).toList()
          : const <String>[];

      return home.CityScreenArgs(
        countryId: countryId,
        countryName: countryName,
        countryArtAsset: countryArtAsset,
        headerArtAsset: headerArtAsset,
        heroTag: heroTag,
        cityIds: cityIds,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final raw = ModalRoute.of(context)?.settings.arguments;
    final args = _parseArgs(raw);

    if (args == null) {
      return const Scaffold(
        body: Center(child: Text('CityScreenArgs is required')),
      );
    }

    // Country flow audio: play country track and keep it through City->Level->Quiz.
    AudioManager.instance.playBgm(args.countryId);

    final appState = ref.watch(appStateProvider);

    // AppStateRules.md: запрещено открывать сервисные/переходные экраны во время Quiz
    if (appState == AppState.quizActive || appState == AppState.results) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
      return const Scaffold(body: SizedBox.shrink());
    }

    final progressAsync = ref.watch(countryProgressProvider(args.countryId));

    return progressAsync.when(
      data: (p) => _CityScreenBody(args: args, progress: p),
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) =>
          Scaffold(body: Center(child: Text('Progress error: $e'))),
    );
  }
}

class _CityScreenBody extends StatelessWidget {
  final home.CityScreenArgs args;
  final CountryProgress progress;

  const _CityScreenBody({required this.args, required this.progress});

  String _cityName(int i) {
    if (args.cityIds.isNotEmpty && args.cityIds.length >= i) {
      final id = args.cityIds[i - 1];
      final name = id
          .replaceAll('japan_', '')
          .replaceAll('egypt_', '')
          .replaceAll('france_', '')
          .replaceAll('brazil_', '')
          .replaceAll('norway_', '')
          .replaceAll(RegExp(r'[_\d]+'), ' ') // strip underscores and digits
          .trim();
      if (name.isNotEmpty) {
        return name[0].toUpperCase() + name.substring(1);
      }
    }
    return 'City $i';
  }

  String? _cityArtAsset(String cityId, int cityIndex) {
    // FIX: pubspec.yaml включает assets/ui/cities/
    if (args.cityIds.isNotEmpty && args.cityIds.length >= cityIndex) {
      final stableId = args.cityIds[cityIndex - 1];
      return 'assets/ui/cities/${args.countryId}/$stableId.png';
    }
    return 'assets/ui/cities/${args.countryId}/$cityId.png';
  }

  String _countryHeaderFallback() =>
      'assets/ui/countries/${args.countryId}.png';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // AppBar отсутствует (Экран городов.md)
      body: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              args.countryArtAsset,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          Positioned.fill(
            child: Container(color: const Color(0xFFFFFFFF).withOpacity(0.55)),
          ),
          CustomScrollView(
            physics:
                const ClampingScrollPhysics(), // FIX: AnimationSystem.md (Scroll physics = clamped)
            slivers: [
              SliverPersistentHeader(
                pinned: false,
                delegate: _CountryHeaderDelegate(
                  minExtentPx: 60,
                  maxExtentPx: 120,
                  heroTag: args.heroTag, // NEW
                  countryName: args.countryName,
                  artAsset: args.headerArtAsset,
                  fallbackArtAsset: _countryHeaderFallback(),
                  onBack: () async {
                    final didPop = await Navigator.of(context).maybePop();
                    if (!didPop && context.mounted) {
                      Navigator.of(context)
                          .pushNamedAndRemoveUntil('/home', (r) => false);
                    }
                  },
                  onSettings: () =>
                      Navigator.of(context).pushNamed('/settings'),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                sliver: SliverList.separated(
                  itemCount: GameConfig.citiesPerCountry,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, index) {
                    final cityIndex = index + 1;
                    final cityId = 'city_$cityIndex';
                    final cp = progress.cities[cityId]!;
                    final locked = !cp.isUnlocked;

                    return _StaggeredReveal(
                      index: index,
                      child: _CityCard(
                        cityId: cityId,
                        cityLabel: _cityName(cityIndex),
                        completionPct: cp.completionPct,
                        locked: locked,
                        artAsset: _cityArtAsset(cityId, cityIndex),
                        onTap: () {
                          if (locked) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text(
                                      'Пройди предыдущий город на 1★ во всех уровнях')),
                            );
                            return;
                          }
                          final stableId = (args.cityIds.isNotEmpty &&
                                  args.cityIds.length >= cityIndex)
                              ? args.cityIds[cityIndex - 1]
                              : null;

                          Navigator.of(context).push(
                            AnimationRoutes.cardToTopArea(
                              page: const LevelScreen(),
                              settings: RouteSettings(
                                name: LevelScreen.routeName,
                                arguments: LevelScreenArgs(
                                  countryId: args.countryId,
                                  countryName: args.countryName,
                                  cityId: cityId,
                                  cityName: _cityName(cityIndex),
                                  cityArtAsset:
                                      _cityArtAsset(cityId, cityIndex),
                                  cityStableId: stableId,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// ------------------------------------------------------------
/// Header (замена AppBar)
/// ------------------------------------------------------------
class _CountryHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double minExtentPx;
  final double maxExtentPx;
  final String heroTag; // NEW
  final String countryName;
  final String? artAsset;
  final String? fallbackArtAsset;
  final VoidCallback onBack;
  final VoidCallback onSettings;

  _CountryHeaderDelegate({
    required this.minExtentPx,
    required this.maxExtentPx,
    required this.heroTag,
    required this.countryName,
    required this.artAsset,
    required this.fallbackArtAsset,
    required this.onBack,
    required this.onSettings,
  });

  @override
  double get minExtent => minExtentPx;

  @override
  double get maxExtent => maxExtentPx;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    final t = (shrinkOffset / (maxExtentPx - minExtentPx)).clamp(0.0, 1.0);
    final radius = lerpDouble(22, 14, t)!;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (artAsset != null)
              Image.asset(
                artAsset!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) {
                  if (fallbackArtAsset == null)
                    return Container(color: Colors.black12);
                  return Image.asset(
                    fallbackArtAsset!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Container(color: Colors.black12),
                  );
                },
              )
            else if (fallbackArtAsset != null)
              Image.asset(
                fallbackArtAsset!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(color: Colors.black12),
              )
            else
              Container(color: Colors.black12),
            Container(color: Colors.black.withOpacity(0.20)),
            Positioned.fill(
              child: Align(
                alignment: Alignment.center,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _HeaderActionButton(
                        onTap: onBack,
                        icon: Icons.arrow_back_ios_new_rounded,
                      ),
                      _HeaderActionButton(
                        onTap: onSettings,
                        icon: Icons.settings_rounded,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Center(
              child: Text(
                countryName,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );

    return header;
  }

  @override
  bool shouldRebuild(covariant _CountryHeaderDelegate old) {
    return old.countryName != countryName ||
        old.artAsset != artAsset ||
        old.heroTag != heroTag ||
        old.minExtentPx != minExtentPx ||
        old.maxExtentPx != maxExtentPx;
  }
}

class _HeaderActionButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _HeaderActionButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkResponse(
        onTap: onTap,
        highlightShape: BoxShape.circle,
        radius: 34,
        child: SizedBox(
          width: 64,
          height: 64,
          child: Center(
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.42),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 28,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ------------------------------------------------------------
/// City card with lock blur (Экран городов.md)
/// ------------------------------------------------------------
class _CityCard extends StatelessWidget {
  final String cityId;
  final String cityLabel;
  final int completionPct;
  final bool locked;
  final String? artAsset;
  final VoidCallback onTap;

  const _CityCard({
    required this.cityId,
    required this.cityLabel,
    required this.completionPct,
    required this.locked,
    required this.artAsset,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);

    return ClipRRect(
      borderRadius: radius,
      child: Material(
        color: Colors.white,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 120,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (artAsset != null)
                  Image.asset(
                    artAsset!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        Container(color: Colors.black12),
                  )
                else
                  Container(color: Colors.black12),
                Container(color: Colors.black.withOpacity(0.15)),

                // Content
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cityLabel,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 18),
                      ),
                      const Spacer(),
                      Row(
                        children: [
                          Expanded(
                            child: _ProgressBar(pct: completionPct),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            '$completionPct%',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                if (locked) ...[
                  // blur + dark overlay 40% (Экран городов.md)
                  BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                    child: Container(color: Colors.black.withOpacity(0.40)),
                  ),
                  Center(
                    child: Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.35),
                        shape: BoxShape.circle,
                      ),
                      child:
                          const Icon(Icons.lock, color: Colors.white, size: 28),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StaggeredReveal extends StatefulWidget {
  final int index;
  final Widget child;
  const _StaggeredReveal({required this.index, required this.child});

  @override
  State<_StaggeredReveal> createState() => _StaggeredRevealState();
}

class _StaggeredRevealState extends State<_StaggeredReveal> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: 50 * widget.index), () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: _visible ? 1 : 0,
      duration: const Duration(milliseconds: 240),
      child: AnimatedSlide(
        offset: _visible ? Offset.zero : const Offset(0, -0.04),
        duration: const Duration(milliseconds: 240),
        child: widget.child,
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  final int pct;
  const _ProgressBar({required this.pct});

  @override
  Widget build(BuildContext context) {
    final v = (pct / 100).clamp(0.0, 1.0);

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: LinearProgressIndicator(
        value: v,
        minHeight: 10,
        backgroundColor: Colors.black12,
      ),
    );
  }
}
