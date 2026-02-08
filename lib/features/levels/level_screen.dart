import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/navigation/animation_routes.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/features/quiz/quiz_screen.dart';

class LevelScreenArgs {
  final String countryId;
  final String countryName;
  final String cityId; // city_1..city_5
  final String cityName; // "City 1"
  final String? cityArtAsset;

  const LevelScreenArgs({
    required this.countryId,
    required this.countryName,
    required this.cityId,
    required this.cityName,
    this.cityArtAsset,
  });

  static LevelScreenArgs? parse(Object? raw) {
    if (raw is LevelScreenArgs) return raw;
    if (raw is Map) {
      final m = raw.cast<String, dynamic>();
      final countryId = m['countryId'] as String?;
      final countryName = m['countryName'] as String?;
      final cityId = m['cityId'] as String?;
      final cityName = m['cityName'] as String?;
      if (countryId == null || countryName == null || cityId == null || cityName == null) return null;
      return LevelScreenArgs(
        countryId: countryId,
        countryName: countryName,
        cityId: cityId,
        cityName: cityName,
        cityArtAsset: m['cityArtAsset'] as String?,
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
  bool _energyPopupOpen = false;
  Timer? _energyTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _args ??= LevelScreenArgs.parse(ModalRoute.of(context)?.settings.arguments);
    if (_args != null && _loading) {
      _loadProgress();
    }
  }

  Future<void> _startLevel(int levelIndex) async {
    final a = _args;
    if (a == null) return;
    final ok = await _consumeEnergy(1);
    if (!ok) {
      await _showEnergyZeroPopup();
      return;
    }

    final attemptIndex = _getAttemptIndex(levelIndex);
    await _incrementLevelPlays(levelIndex);

    final quizArgs = {
      'countryId': a.countryId,
      'cityId': a.cityId,
      'levelIndex': levelIndex,
      'attemptIndex': attemptIndex,
      'playerId': 'local',
      'mode': 'normal',
    };

    await Navigator.of(context).push(
      AnimationRoutes.levelToQuiz(
        page: const QuizScreen(),
        settings: RouteSettings(name: QuizScreen.routeName, arguments: quizArgs),
      ),
    );

    await _loadProgress();
  }

  @override
  Widget build(BuildContext context) {
    final a = _args;
    if (a == null) {
      return const Scaffold(body: Center(child: Text('LevelScreenArgs is required')));
    }

    if (_loading || _cityProgress == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0E0F12),
        body: SafeArea(child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }

    final cityPct = _cityProgress!['completionPct'] as int? ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      body: Stack(
        children: [
          Positioned.fill(
            child: Image.asset(
              a.cityArtAsset ?? 'assets/bg/cities/cities_${a.countryId}.png',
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
                delegate: _CityHeaderDelegate(
                  minExtentPx: 60,
                  maxExtentPx: 120,
                  heroTag: '${a.cityId}_header',
                  cityName: a.cityName,
                  pct: cityPct,
                  artAsset: a.cityArtAsset,
                  onBack: () => Navigator.of(context).maybePop(),
                  onSettings: () => Navigator.of(context).pushNamed('/settings'),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                sliver: SliverList.separated(
                  itemCount: 5,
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
                        artAssets: [
                          ...levelArts,
                          if (a.cityArtAsset != null) a.cityArtAsset!,
                        ],
                        onTap: () {
                          if (!unlocked) {
                            _snack('Пройди предыдущий уровень минимум на 1★');
                            return;
                          }
                          _startLevel(levelIndex);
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
    final levels = (city['levels'] is Map) ? Map<String, dynamic>.from(city['levels'] as Map) : <String, dynamic>{};
    for (int i = 1; i <= 5; i++) {
      levels.putIfAbsent('$i', () => {'bestStars': 0, 'bestCorrect': 0, 'bestTimeMs': null, 'plays': 0});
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
    for (int i = 1; i <= 5; i++) {
      final node = levels['$i'];
      if (node is Map) sumStars += ((node['bestStars'] as num?)?.toInt() ?? 0);
    }
    const maxStars = 15;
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
    final citySlug = _citySlug(cityId, country);
    final citySlugNorm = _normalizeSlug(citySlug);
    final cityIdNorm = _normalizeSlug(cityId);

    final candidates = <String>[];
    if (citySlug != null && citySlug.isNotEmpty) {
      candidates.addAll([
        'assets/ui/levels/$country/$citySlug/${country}_${citySlug}_$levelIndex.png',
        'assets/ui/levels/$country/$citySlug/${citySlug}_$levelIndex.png',
        'assets/ui/levels/$country/$citySlug/$levelIndex.png',
      ]);
    }
    if (citySlugNorm != null && citySlugNorm.isNotEmpty && citySlugNorm != citySlug) {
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
      obj = (raw == null || raw.trim().isEmpty) ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      obj = <String, dynamic>{};
    }

    obj['cities'] ??= <String, dynamic>{};
    final cities = (obj['cities'] is Map) ? Map<String, dynamic>.from(obj['cities'] as Map) : <String, dynamic>{};
    final city = (cities[a.cityId] is Map) ? Map<String, dynamic>.from(cities[a.cityId] as Map) : <String, dynamic>{};
    city['levels'] ??= <String, dynamic>{};
    final levels = (city['levels'] is Map) ? Map<String, dynamic>.from(city['levels'] as Map) : <String, dynamic>{};
    final keyLevel = '$levelIndex';
    final node = (levels[keyLevel] is Map) ? Map<String, dynamic>.from(levels[keyLevel] as Map) : <String, dynamic>{};
    final plays = (node['plays'] as num?)?.toInt() ?? 0;
    node['plays'] = plays + 1;
    levels[keyLevel] = node;
    city['levels'] = levels;
    cities[a.cityId] = city;
    obj['cities'] = cities;

    await prefs.setString(key, jsonEncode(obj));

    if (mounted && _cityProgress != null) {
      setState(() {
        final localLevels = _cityProgress!['levels'] as Map<String, dynamic>? ?? <String, dynamic>{};
        final localNode = (localLevels[keyLevel] is Map) ? Map<String, dynamic>.from(localLevels[keyLevel] as Map) : <String, dynamic>{};
        final localPlays = (localNode['plays'] as num?)?.toInt() ?? 0;
        localNode['plays'] = localPlays + 1;
        localLevels[keyLevel] = localNode;
        _cityProgress!['levels'] = localLevels;
      });
    }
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
        'energy': {'current': 10, 'max': 10, 'regenRateSec': 1200, 'lastUpdateAt': now},
        'progress': {'cities': {}},
        'roleProgress': {},
        'achievements': {},
      };
      await prefs.setString(StorageKeys.profileSnapshotJson, jsonEncode({'profileSnapshot': snap}));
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
    final energyRaw = (snap['energy'] is Map) ? Map<String, dynamic>.from(snap['energy'] as Map) : <String, dynamic>{};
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
        'energy': {'current': 10, 'max': 10, 'regenRateSec': 1200, 'lastUpdateAt': now},
        'progress': {'cities': {}},
        'roleProgress': {},
        'achievements': {},
      };
      hasContainer = true;
      container = {'profileSnapshot': snap};
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final energyRaw = (snap['energy'] is Map) ? Map<String, dynamic>.from(snap['energy'] as Map) : <String, dynamic>{};
    final energy = _recomputeEnergy(energyRaw, now);
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    if (cur < cost) return false;

    final max = (energy['max'] as num?)?.toInt() ?? 10;
    final newEnergy = Map<String, dynamic>.from(energy)
      ..['current'] = (cur - cost).clamp(0, max)
      ..['lastUpdateAt'] = now;
    snap['energy'] = newEnergy;

    if (hasContainer) {
      container['profileSnapshot'] = snap;
      await prefs.setString(StorageKeys.profileSnapshotJson, jsonEncode(container));
    } else {
      await prefs.setString(StorageKeys.profileSnapshotJson, jsonEncode(snap));
    }
    return true;
  }

  Map<String, dynamic> _recomputeEnergy(Map<String, dynamic> energy, int nowMs) {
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

  int _nextEnergyInSec(Map<String, dynamic> energy, int nowMs) {
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final max = (energy['max'] as num?)?.toInt() ?? 10;
    final regenRateSec = (energy['regenRateSec'] as num?)?.toInt() ?? 1200;
    final lastUpdateAt = (energy['lastUpdateAt'] as num?)?.toInt() ?? nowMs;
    if (cur >= max) return 0;
    final elapsedSec = ((nowMs - lastUpdateAt) / 1000).floor();
    final into = elapsedSec % regenRateSec;
    return (regenRateSec - into).clamp(0, regenRateSec);
  }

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
            _energyTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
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
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: const Text('Нет энергии', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Следующая энергия через:', style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 8),
                  Text('$mm:$ss', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 22)),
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
                    Navigator.of(context).pushNamed('/shop', arguments: 'energy');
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
}

class _CityHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double minExtentPx;
  final double maxExtentPx;
  final String heroTag;
  final String cityName;
  final int pct;
  final String? artAsset;
  final VoidCallback onBack;
  final VoidCallback onSettings;

  _CityHeaderDelegate({
    required this.minExtentPx,
    required this.maxExtentPx,
    required this.heroTag,
    required this.cityName,
    required this.pct,
    required this.artAsset,
    required this.onBack,
    required this.onSettings,
  });

  @override
  double get minExtent => minExtentPx;

  @override
  double get maxExtent => maxExtentPx;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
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
              Image.asset(artAsset!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: Colors.black12))
            else
              Container(color: Colors.black12),
            Container(color: Colors.black.withOpacity(0.2)),
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _HeaderIconButton(
                      onTap: onBack,
                      child: Image.asset(
                        'assets/ui/buttons/back.png',
                        width: 60,
                        height: 60,
                        fit: BoxFit.contain,
                      ),
                    ),
                    _HeaderIconButton(
                      onTap: onSettings,
                      child: Image.asset(
                        'assets/ui/icons/settings.png',
                        width: 60,
                        height: 60,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 14,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      cityName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text('$pct%', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _CityHeaderDelegate old) {
    return old.cityName != cityName || old.pct != pct || old.artAsset != artAsset || old.minExtentPx != minExtentPx;
  }
}

class _HeaderIconButton extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;

  const _HeaderIconButton({required this.child, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: onTap,
      child: SizedBox(
        width: 88,
        height: 88,
        child: Center(child: child),
      ),
    );
  }
}

class _LevelCard extends StatelessWidget {
  final int levelIndex;
  final int bestStars;
  final bool unlocked;
  final List<String> artAssets;
  final VoidCallback onTap;

  const _LevelCard({
    required this.levelIndex,
    required this.bestStars,
    required this.unlocked,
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
          onTap: onTap,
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
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18),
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
                            child: Icon(Icons.lock, color: Colors.white, size: 28),
                          ),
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
