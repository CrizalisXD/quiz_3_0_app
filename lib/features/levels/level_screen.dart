import 'dart:async';
import 'dart:convert';
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/audio/audio_manager.dart';
import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/navigation/animation_routes.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/core/utils/energy_utils.dart';
import 'package:quiz_3_0_app/features/quiz/quiz_screen.dart';
import 'package:quiz_3_0_app/core/testing/e2e_test_mode.dart';
import 'package:quiz_3_0_app/core/testing/app_test_keys.dart';
import 'package:quiz_3_0_app/core/navigation/nav_routes.dart' as nav;

class LevelScreenArgs {
  final String countryId;
  final String countryName;
  final String cityId; // city_1..city_5
  final String cityName; // "City 1"
  final String? cityArtAsset;
  final String? cityStableId; // e.g. japan_tokyo_1 (for assets)

  const LevelScreenArgs({
    required this.countryId,
    required this.countryName,
    required this.cityId,
    required this.cityName,
    this.cityArtAsset,
    this.cityStableId,
  });

  static LevelScreenArgs? parse(Object? raw) {
    if (raw is LevelScreenArgs) return raw;
    if (raw is Map) {
      final m = raw.cast<String, dynamic>();
      final countryId = m['countryId'] as String?;
      final countryName = m['countryName'] as String?;
      final cityId = m['cityId'] as String?;
      final cityName = m['cityName'] as String?;
      if (countryId == null ||
          countryName == null ||
          cityId == null ||
          cityName == null) return null;
      return LevelScreenArgs(
        countryId: countryId,
        countryName: countryName,
        cityId: cityId,
        cityName: cityName,
        cityArtAsset: m['cityArtAsset'] as String?,
        cityStableId: m['cityStableId'] as String?,
      );
    }
    return null;
  }
}

class LevelScreen extends StatefulWidget {
  static const routeName = '/levels';
  const LevelScreen({super.key});

  @override
  State<LevelScreen> createState() => _LevelScreenState();
}

class _LevelScreenState extends State<LevelScreen> {
  LevelScreenArgs? _args;
  Map<String, dynamic>? _cityProgress;
  bool _loading = true;
  int? _startingLevelIndex;
  bool _startInFlight = false;
  bool _energyPopupOpen = false;
  Timer? _energyTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _args ??= LevelScreenArgs.parse(ModalRoute.of(context)?.settings.arguments);
    if (_args != null) {
      AudioManager.instance.playBgm(_args!.countryId);
    }
    if (_args != null && _loading) {
      _loadProgress();
    }
  }

  Future<void> _startLevel(int levelIndex) async {
    final a = _args;
    if (a == null || _startInFlight) return;
    _startInFlight = true;

    bool energyConsumed = false;
    bool playsIncremented = false;

    try {
      if (!E2ETestMode.enabled) {
        final ok = await _consumeEnergy(GameConfig.energyCostPerLevel);
        if (!ok) {
          await _showEnergyZeroPopup();
          return;
        }
        energyConsumed = true;
      }

      final attemptIndex = _getAttemptIndex(levelIndex);
      if (!E2ETestMode.enabled) {
        await _incrementLevelPlays(levelIndex);
        playsIncremented = true;
      }

      final quizArgs = {
        'countryId': a.countryId,
        'cityId': a.cityId,
        'levelIndex': levelIndex,
        'attemptIndex': attemptIndex,
        'playerId': 'local',
      };

      final settings = RouteSettings(name: QuizScreen.routeName, arguments: quizArgs);
      final result = await Navigator.of(context).push(
        E2ETestMode.enabled
            ? MaterialPageRoute(settings: settings, builder: (_) => const QuizScreen())
            : AnimationRoutes.levelToQuiz(page: const QuizScreen(), settings: settings),
      );

      await _loadProgress();
      if (!mounted) return;

      if (result is Map) {
        final action = result['action'];
        if (action == 'home') {
          Navigator.of(context).pushNamedAndRemoveUntil('/home', (r) => false);
          return;
        }
        if (action == 'retry') {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _startLevel(levelIndex);
          });
          return;
        }
        if (action == 'next') {
          if (levelIndex < GameConfig.levelsPerCity) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _startLevel(levelIndex + 1);
            });
          } else {
            Navigator.of(context).maybePop();
          }
          return;
        }
      }
    } catch (e) {
      if (energyConsumed) {
        await _refundEnergy(GameConfig.energyCostPerLevel);
      }
      if (playsIncremented) {
        await _decrementLevelPlays(levelIndex);
      }
      if (mounted) {
        _snack('Не удалось открыть уровень. Попробуйте снова.');
      }
      assert(() {
        debugPrint('Start level failed: $e');
        return true;
      }());
    } finally {
      _startInFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = _args;
    if (a == null) {
      return const Scaffold(
          body: Center(child: Text('LevelScreenArgs is required')));
    }

    if (_loading || _cityProgress == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0E0F12),
        body: SafeArea(
            child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }

    // Strip trailing digits from city name: "Tokyo 1" → "Tokyo"
    final cleanCityName =
        a.cityName.replaceAll(RegExp(r'\s*\d+\s*$'), '').trim();
    final headerArt =
        a.cityArtAsset ?? 'assets/bg/cities/cities_${a.countryId}.png';

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      body: Stack(
        children: [
          const SizedBox.shrink(key: Key(AppTestKeys.levelScreen)),
          const SizedBox.shrink(key: Key(AppTestKeys.levelReady)),
          Positioned.fill(
            child: Image.asset(
              headerArt,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          ),
          Positioned.fill(
            child: Container(color: const Color(0xFFFFFFFF).withOpacity(0.55)),
          ),
          CustomScrollView(
            physics: const ClampingScrollPhysics(),
            slivers: [
              SliverPersistentHeader(
                pinned: false,
                delegate: _LevelHeaderDelegate(
                  minExtentPx: 60,
                  maxExtentPx: 120,
                  cityName: cleanCityName,
                  artAsset: headerArt,
                  onBack: () async {
                    final didPop = await Navigator.of(context).maybePop();
                    if (!didPop && context.mounted) {
                      Navigator.of(context)
                          .pushNamedAndRemoveUntil('/home', (r) => false);
                    }
                  },
                  onSettings: () =>
                      Navigator.of(context).pushNamed(nav.NavRoutes.settings),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                sliver: SliverList.separated(
                  itemCount: GameConfig.levelsPerCity,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, i) {
                    final levelIndex = i + 1;
                    final bestStars = _bestStars(levelIndex);
                    final unlocked = _isLevelUnlocked(levelIndex);
                    final levelArts = _levelArtCandidates(a, levelIndex);

                    return _StaggeredReveal(
                      index: i,
                      child: _LevelCard(
                        levelIndex: levelIndex,
                        bestStars: bestStars,
                        unlocked: unlocked,
                        busy: _startingLevelIndex == levelIndex,
                        artAssets: [
                          ...levelArts,
                          if (a.cityArtAsset != null) a.cityArtAsset!,
                        ],
                        onTap: () {
                          if (!unlocked) {
                            _snack('Пройди предыдущий уровень минимум на 1★');
                            return;
                          }
                          if (_startingLevelIndex != null) return;
                          setState(() => _startingLevelIndex = levelIndex);
                          _startLevel(levelIndex).whenComplete(() {
                            if (!mounted) return;
                            setState(() => _startingLevelIndex = null);
                          });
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

  Future<void> _loadProgress() async {
    final a = _args;
    if (a == null) return;
    setState(() => _loading = true);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('progress.${a.countryId}');
    Map<String, dynamic> city = {};
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded['cities'] is Map) {
          final cities = Map<String, dynamic>.from(decoded['cities'] as Map);
          if (cities[a.cityId] is Map) {
            city = Map<String, dynamic>.from(cities[a.cityId] as Map);
          }
        }
      } catch (_) {}
    }
    city['levels'] ??= <String, dynamic>{};
    final levels = (city['levels'] is Map)
        ? Map<String, dynamic>.from(city['levels'] as Map)
        : <String, dynamic>{};
    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      levels.putIfAbsent(
          '$i',
          () => {
                'bestStars': 0,
                'bestCorrect': 0,
                'bestTimeMs': null,
                'plays': 0
              });
    }
    city['levels'] = levels;
    city['completionPct'] ??= _calcCityPct(levels);
    if (mounted) {
      setState(() {
        _cityProgress = city;
        _loading = false;
      });
    }
  }

  int _calcCityPct(Map<String, dynamic> levels) {
    int sumStars = 0;
    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      final node = levels['$i'];
      if (node is Map) sumStars += ((node['bestStars'] as num?)?.toInt() ?? 0);
    }
    final maxStars = GameConfig.levelsPerCity * GameConfig.maxStarsPerLevel;
    if (sumStars >= maxStars) return 100;
    return ((sumStars / maxStars) * 100.0).floor().clamp(0, 99);
  }

  int _bestStars(int levelIndex) {
    final levels = _cityProgress?['levels'] as Map<String, dynamic>? ?? {};
    final node = levels['$levelIndex'];
    if (node is Map) return ((node['bestStars'] as num?)?.toInt() ?? 0);
    return 0;
  }

  List<String> _levelArtCandidates(LevelScreenArgs args, int levelIndex) {
    final country = args.countryId;
    final cityId = args.cityId;
    final stableId = args.cityStableId;
    final citySlug = _citySlug(stableId ?? cityId, country);
    final citySlugNorm = _normalizeSlug(citySlug);
    final cityIdNorm = _normalizeSlug(stableId ?? cityId);

    final candidates = <String>[];
    if (citySlug != null && citySlug.isNotEmpty) {
      candidates.addAll([
        'assets/ui/levels/$country/$citySlug/${country}_${citySlug}_$levelIndex.png',
        'assets/ui/levels/$country/$citySlug/${citySlug}_$levelIndex.png',
        'assets/ui/levels/$country/$citySlug/$levelIndex.png',
      ]);
    }
    if (citySlugNorm != null &&
        citySlugNorm.isNotEmpty &&
        citySlugNorm != citySlug) {
      candidates.addAll([
        'assets/ui/levels/$country/$citySlugNorm/${country}_${citySlugNorm}_$levelIndex.png',
        'assets/ui/levels/$country/$citySlugNorm/${citySlugNorm}_$levelIndex.png',
        'assets/ui/levels/$country/$citySlugNorm/$levelIndex.png',
      ]);
    }

    candidates.addAll([
      'assets/ui/levels/$country/$cityId/${country}_${cityId}_$levelIndex.png',
      'assets/ui/levels/$country/$cityId/${cityId}_$levelIndex.png',
      'assets/ui/levels/$country/$cityId/$levelIndex.png',
    ]);
    if (cityIdNorm != null && cityIdNorm.isNotEmpty && cityIdNorm != cityId) {
      candidates.addAll([
        'assets/ui/levels/$country/$cityIdNorm/${country}_${cityIdNorm}_$levelIndex.png',
        'assets/ui/levels/$country/$cityIdNorm/${cityIdNorm}_$levelIndex.png',
        'assets/ui/levels/$country/$cityIdNorm/$levelIndex.png',
      ]);
    }

    final seen = <String>{};
    final ordered = <String>[];
    for (final c in candidates) {
      final v = c.trim();
      if (v.isEmpty) continue;
      if (seen.add(v)) ordered.add(v);
    }
    return ordered;
  }

  String? _citySlug(String cityId, String countryId) {
    var slug = cityId;
    if (slug.startsWith('${countryId}_')) {
      slug = slug.substring(countryId.length + 1);
    }
    slug = slug.replaceAll(RegExp(r'_\d+$'), '');
    slug = slug.trim();
    if (slug.isEmpty) return null;
    return slug;
  }

  String? _normalizeSlug(String? raw) {
    if (raw == null) return null;
    final s = raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    return s.isEmpty ? null : s;
  }

  int _getAttemptIndex(int levelIndex) {
    final levels = _cityProgress?['levels'] as Map<String, dynamic>? ?? {};
    final node = levels['$levelIndex'];
    if (node is Map) return ((node['plays'] as num?)?.toInt() ?? 0);
    return 0;
  }

  Future<void> _incrementLevelPlays(int levelIndex) async {
    final a = _args;
    if (a == null) return;
    final prefs = await SharedPreferences.getInstance();
    final key = 'progress.${a.countryId}';
    final raw = prefs.getString(key);

    Map<String, dynamic> obj;
    try {
      obj = (raw == null || raw.trim().isEmpty)
          ? <String, dynamic>{}
          : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      obj = <String, dynamic>{};
    }

    obj['cities'] ??= <String, dynamic>{};
    final cities = (obj['cities'] is Map)
        ? Map<String, dynamic>.from(obj['cities'] as Map)
        : <String, dynamic>{};
    final city = (cities[a.cityId] is Map)
        ? Map<String, dynamic>.from(cities[a.cityId] as Map)
        : <String, dynamic>{};
    city['levels'] ??= <String, dynamic>{};
    final levels = (city['levels'] is Map)
        ? Map<String, dynamic>.from(city['levels'] as Map)
        : <String, dynamic>{};
    final keyLevel = '$levelIndex';
    final node = (levels[keyLevel] is Map)
        ? Map<String, dynamic>.from(levels[keyLevel] as Map)
        : <String, dynamic>{};
    final plays = (node['plays'] as num?)?.toInt() ?? 0;
    node['plays'] = plays + 1;
    levels[keyLevel] = node;
    city['levels'] = levels;
    cities[a.cityId] = city;
    obj['cities'] = cities;

    await prefs.setString(key, jsonEncode(obj));

    if (mounted && _cityProgress != null) {
      setState(() {
        final localLevels = _cityProgress!['levels'] as Map<String, dynamic>? ??
            <String, dynamic>{};
        final localNode = (localLevels[keyLevel] is Map)
            ? Map<String, dynamic>.from(localLevels[keyLevel] as Map)
            : <String, dynamic>{};
        final localPlays = (localNode['plays'] as num?)?.toInt() ?? 0;
        localNode['plays'] = localPlays + 1;
        localLevels[keyLevel] = localNode;
        _cityProgress!['levels'] = localLevels;
      });
    }
  }

  Future<void> _decrementLevelPlays(int levelIndex) async {
    final a = _args;
    if (a == null) return;
    final prefs = await SharedPreferences.getInstance();
    final key = 'progress.${a.countryId}';
    final raw = prefs.getString(key);
    if (raw == null || raw.trim().isEmpty) return;

    Map<String, dynamic> obj;
    try {
      obj = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }

    final cities = (obj['cities'] is Map)
        ? Map<String, dynamic>.from(obj['cities'] as Map)
        : <String, dynamic>{};
    final city = (cities[a.cityId] is Map)
        ? Map<String, dynamic>.from(cities[a.cityId] as Map)
        : <String, dynamic>{};
    final levels = (city['levels'] is Map)
        ? Map<String, dynamic>.from(city['levels'] as Map)
        : <String, dynamic>{};

    final keyLevel = '$levelIndex';
    final node = (levels[keyLevel] is Map)
        ? Map<String, dynamic>.from(levels[keyLevel] as Map)
        : <String, dynamic>{};
    final plays = (node['plays'] as num?)?.toInt() ?? 0;
    node['plays'] = plays > 0 ? plays - 1 : 0;
    levels[keyLevel] = node;
    city['levels'] = levels;
    cities[a.cityId] = city;
    obj['cities'] = cities;
    await prefs.setString(key, jsonEncode(obj));
  }

  bool _isLevelUnlocked(int levelIndex) {
    if (levelIndex == 1) return true;
    final prevStars = _bestStars(levelIndex - 1);
    return prevStars >= 1;
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  Future<Map<String, dynamic>> _readProfileSnapshot() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(StorageKeys.profileSnapshotJson);
    Map<String, dynamic> snap = {};
    if (raw == null || raw.trim().isEmpty) {
      final now = DateTime.now().millisecondsSinceEpoch;
      snap = {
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
      await prefs.setString(StorageKeys.profileSnapshotJson,
          jsonEncode({'profileSnapshot': snap}));
      return Map<String, dynamic>.from(snap);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['profileSnapshot'] is Map) {
        snap = Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
      } else if (decoded is Map) {
        snap = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return snap;
  }

  Future<Map<String, dynamic>> _readEnergy() async {
    final snap = await _readProfileSnapshot();
    final now = DateTime.now().millisecondsSinceEpoch;
    final energyRaw = (snap['energy'] is Map)
        ? Map<String, dynamic>.from(snap['energy'] as Map)
        : <String, dynamic>{};
    return _recomputeEnergy(energyRaw, now);
  }

  Future<bool> _consumeEnergy(int cost) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(StorageKeys.profileSnapshotJson);
    Map<String, dynamic> snap = {};
    Map<String, dynamic> container = {};
    bool hasContainer = false;

    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded['profileSnapshot'] is Map) {
          hasContainer = true;
          container = Map<String, dynamic>.from(decoded);
          snap = Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
        } else if (decoded is Map) {
          snap = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    if (snap.isEmpty) {
      final now = DateTime.now().millisecondsSinceEpoch;
      snap = {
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
      hasContainer = true;
      container = {'profileSnapshot': snap};
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final energyRaw = (snap['energy'] is Map)
        ? Map<String, dynamic>.from(snap['energy'] as Map)
        : <String, dynamic>{};
    final energy = _recomputeEnergy(energyRaw, now);
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    if (cur < cost) return false;

    final max = (energy['max'] as num?)?.toInt() ?? GameConfig.maxEnergy;
    final newEnergy = Map<String, dynamic>.from(energy)
      ..['current'] = (cur - cost).clamp(0, max)
      ..['lastUpdateAt'] = now;
    snap['energy'] = newEnergy;

    if (hasContainer) {
      container['profileSnapshot'] = snap;
      await prefs.setString(
          StorageKeys.profileSnapshotJson, jsonEncode(container));
    } else {
      await prefs.setString(StorageKeys.profileSnapshotJson, jsonEncode(snap));
    }
    return true;
  }

  Future<void> _refundEnergy(int amount) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(StorageKeys.profileSnapshotJson);
    if (raw == null || raw.trim().isEmpty) return;

    Map<String, dynamic> snap = {};
    Map<String, dynamic> container = {};
    bool hasContainer = false;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['profileSnapshot'] is Map) {
        hasContainer = true;
        container = Map<String, dynamic>.from(decoded);
        snap = Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
      } else if (decoded is Map) {
        snap = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      return;
    }
    if (snap.isEmpty) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final energyRaw = (snap['energy'] is Map)
        ? Map<String, dynamic>.from(snap['energy'] as Map)
        : <String, dynamic>{};
    final energy = _recomputeEnergy(energyRaw, now);
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final max = (energy['max'] as num?)?.toInt() ?? GameConfig.maxEnergy;
    energy['current'] = (cur + amount).clamp(0, max);
    energy['lastUpdateAt'] = now;
    snap['energy'] = energy;

    if (hasContainer) {
      container['profileSnapshot'] = snap;
      await prefs.setString(
          StorageKeys.profileSnapshotJson, jsonEncode(container));
    } else {
      await prefs.setString(StorageKeys.profileSnapshotJson, jsonEncode(snap));
    }
  }

  // FIX #3: Delegate to unified EnergyUtils
  Map<String, dynamic> _recomputeEnergy(
          Map<String, dynamic> energy, int nowMs) =>
      EnergyUtils.recompute(energy, nowMs);

  int _nextEnergyInSec(Map<String, dynamic> energy, int nowMs) =>
      EnergyUtils.nextRegenInSec(energy, nowMs);

  Future<void> _showEnergyZeroPopup() async {
    if (_energyPopupOpen) return;
    _energyPopupOpen = true;
    int nextSec = 0;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setState) {
            _energyTimer?.cancel();
            _energyTimer =
                Timer.periodic(const Duration(seconds: 1), (_) async {
              final now = DateTime.now().millisecondsSinceEpoch;
              final energy = await _readEnergy();
              final cur = (energy['current'] as int? ?? 0);
              if (cur > 0) {
                if (Navigator.of(ctx).canPop()) Navigator.of(ctx).pop();
                return;
              }
              setState(() {
                nextSec = _nextEnergyInSec(energy, now);
              });
            });

            final mm = (nextSec ~/ 60).toString().padLeft(2, '0');
            final ss = (nextSec % 60).toString().padLeft(2, '0');

            return AlertDialog(
              backgroundColor: const Color(0xFF151822),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18)),
              title: const Text('Нет энергии',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w900)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Следующая энергия через:',
                      style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 8),
                  Text('$mm:$ss',
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 22)),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Подождать'),
                ),
                ElevatedButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    Navigator.of(context)
                        .pushNamed('/shop', arguments: 'energy');
                  },
                  child: const Text('В магазин'),
                ),
              ],
            );
          },
        );
      },
    ).whenComplete(() {
      _energyTimer?.cancel();
      _energyTimer = null;
      _energyPopupOpen = false;
    });
  }

  @override
  void dispose() {
    _energyTimer?.cancel();
    super.dispose();
  }
}

/// ------------------------------------------------------------
/// Level header delegate (art + overlay + back button + city name)
/// ------------------------------------------------------------
class _LevelHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double minExtentPx;
  final double maxExtentPx;
  final String cityName;
  final String? artAsset;
  final VoidCallback onBack;
  final VoidCallback onSettings;

  _LevelHeaderDelegate({
    required this.minExtentPx,
    required this.maxExtentPx,
    required this.cityName,
    required this.artAsset,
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

    return Padding(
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
                cityName,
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
  }

  @override
  bool shouldRebuild(covariant _LevelHeaderDelegate old) {
    return old.cityName != cityName ||
        old.artAsset != artAsset ||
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

// _CityHeaderDelegate removed — replaced by KumoAppBar

class _LevelCard extends StatelessWidget {
  final int levelIndex;
  final int bestStars;
  final bool unlocked;
  final bool busy;
  final List<String> artAssets;
  final VoidCallback onTap;

  const _LevelCard({
    required this.levelIndex,
    required this.bestStars,
    required this.unlocked,
    this.busy = false,
    required this.artAssets,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    final stars = List.generate(3, (i) {
      final filled = i < bestStars;
      return Icon(
        filled ? Icons.star : Icons.star_border,
        size: 18,
        color: filled ? const Color(0xFFFFD66B) : Colors.white54,
      );
    });

    Widget fallbackBox() {
      return Container(
        decoration: BoxDecoration(
          color: const Color(0xFFE3E6EE),
          borderRadius: radius,
          border: Border.all(color: const Color(0xFFCDD3DF)),
        ),
      );
    }

    final hasArt = artAssets.isNotEmpty;

    return ClipRRect(
      borderRadius: radius,
      child: Material(
        color: Colors.white,
        child: InkWell(
          onTap: busy ? null : onTap,
          child: SizedBox(
            height: 110,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hasArt)
                  _AssetFallbackImage(
                    assets: artAssets,
                    fit: BoxFit.cover,
                    fallback: fallbackBox(),
                  )
                else
                  fallbackBox(),
                if (hasArt) Container(color: Colors.black.withOpacity(0.2)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Уровень $levelIndex',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 18),
                      ),
                      const Spacer(),
                      Row(children: stars),
                    ],
                  ),
                ),
                if (!unlocked)
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: radius,
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                        child: Container(
                          color: Colors.black.withOpacity(0.4),
                          child: const Center(
                            child:
                                Icon(Icons.lock, color: Colors.white, size: 28),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (busy)
                  Positioned.fill(
                    child: Container(
                      color: Colors.black.withOpacity(0.22),
                      child: const Center(
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ),
                  ),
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

class _AssetFallbackImage extends StatelessWidget {
  final List<String> assets;
  final BoxFit fit;
  final Widget fallback;

  const _AssetFallbackImage({
    required this.assets,
    required this.fit,
    required this.fallback,
  });

  @override
  Widget build(BuildContext context) {
    return _buildAt(0);
  }

  Widget _buildAt(int index) {
    if (index >= assets.length) return fallback;
    return Image.asset(
      assets[index],
      fit: fit,
      errorBuilder: (_, __, ___) => _buildAt(index + 1),
    );
  }
}
