import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';

class CountryStatsScreen extends StatefulWidget {
  final String countryId;

  const CountryStatsScreen({super.key, required this.countryId});

  @override
  State<CountryStatsScreen> createState() => _CountryStatsScreenState();
}

class _CountryStatsScreenState extends State<CountryStatsScreen> {
  _CountryStatsVm? _vm;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('progress.${widget.countryId}');

    Map<String, dynamic>? countryProgress;
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final parsed = jsonDecode(raw);
        if (parsed is Map) {
          countryProgress = Map<String, dynamic>.from(parsed);
        }
      } catch (_) {
        countryProgress = null;
      }
    }

    countryProgress ??= await _fallbackCountryProgressFromSnapshot(prefs);

    final vm = _buildVm(countryProgress);
    if (!mounted) return;
    setState(() => _vm = vm);
  }

  Future<Map<String, dynamic>> _fallbackCountryProgressFromSnapshot(
    SharedPreferences prefs,
  ) async {
    final raw = prefs.getString(StorageKeys.profileSnapshotJson);
    if (raw == null || raw.trim().isEmpty) return <String, dynamic>{};

    try {
      final parsed = jsonDecode(raw);
      if (parsed is! Map) return <String, dynamic>{};
      final root = Map<String, dynamic>.from(parsed);
      final snapshot = (root['profileSnapshot'] is Map)
          ? Map<String, dynamic>.from(root['profileSnapshot'] as Map)
          : root;

      final progress = snapshot['progress'];
      if (progress is! Map || progress['cities'] is! Map) {
        return <String, dynamic>{};
      }

      final citiesRaw = Map<String, dynamic>.from(progress['cities'] as Map);
      final cities = <String, dynamic>{};
      for (final entry in citiesRaw.entries) {
        if (!_matchesCountry(entry.key, widget.countryId)) continue;
        if (entry.value is Map) {
          cities[entry.key] = Map<String, dynamic>.from(entry.value as Map);
        }
      }

      if (cities.isEmpty) return <String, dynamic>{};
      return <String, dynamic>{'cities': cities};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  bool _matchesCountry(String cityKey, String countryId) {
    if (cityKey.startsWith('${countryId}_')) return true;
    if (countryId == 'japan' && RegExp(r'^city_[1-5]$').hasMatch(cityKey)) {
      return true;
    }
    return false;
  }

  _CountryStatsVm _buildVm(Map<String, dynamic>? countryProgress) {
    final cities = (countryProgress?['cities'] is Map)
        ? Map<String, dynamic>.from(countryProgress!['cities'] as Map)
        : <String, dynamic>{};

    final cityRows = <_CityRowVm>[];
    final bestLevels = <_BestLevelVm>[];

    int totalStars = 0;
    int totalPlays = 0;
    int completedLevels = 0;
    int perfectLevels = 0;
    int firstTryClears = 0;
    int levelsWithStats = 0;
    int sumBestCorrect = 0;
    int levelsWithBestTime = 0;
    int sumAvgAnswerMs = 0;

    int? lastActivityMs;
    String? lastCompletedLevel;
    int? lastCompletedLevelMs;

    for (final entry in cities.entries) {
      final cityKey = entry.key;
      if (entry.value is! Map) continue;
      final city = Map<String, dynamic>.from(entry.value as Map);
      final levels = (city['levels'] is Map)
          ? Map<String, dynamic>.from(city['levels'] as Map)
          : <String, dynamic>{};

      final cityUnlocked = city['isUnlocked'] != false;
      int cityStars = 0;
      int cityPlays = 0;
      int cityCompleted = 0;

      for (int level = 1; level <= GameConfig.levelsPerCity; level++) {
        final node = levels['$level'];
        if (node is! Map) continue;

        final bestStars = ((node['bestStars'] as num?)?.toInt() ?? 0)
            .clamp(0, GameConfig.maxStarsPerLevel);
        final bestCorrect = ((node['bestCorrect'] as num?)?.toInt() ?? 0)
            .clamp(0, GameConfig.questionsPerLevel);
        final bestTimeMs = (node['bestTimeMs'] as num?)?.toInt();
        final plays = ((node['plays'] as num?)?.toInt() ?? 0).clamp(0, 999999);
        final firstClearAttempt =
            (node['firstClearAttemptIndex'] as num?)?.toInt();
        final nodeLastPlayedAt = (node['lastPlayedAt'] as num?)?.toInt();

        cityStars += bestStars;
        cityPlays += plays;
        totalStars += bestStars;
        totalPlays += plays;

        if (plays > 0) {
          levelsWithStats++;
          sumBestCorrect += bestCorrect;
        }

        if (bestTimeMs != null && bestTimeMs > 0) {
          levelsWithBestTime++;
          sumAvgAnswerMs += (bestTimeMs / GameConfig.questionsPerLevel).round();
        }

        if (bestStars > 0) {
          cityCompleted++;
          completedLevels++;
          if (bestStars == 3) perfectLevels++;

          final isFirstTry = (firstClearAttempt == 0) ||
              (firstClearAttempt == null && plays <= 1);
          if (isFirstTry) {
            firstTryClears++;
          }

          final lvlTitle = '${_cityTitle(cityKey)} • Уровень $level';
          if ((nodeLastPlayedAt ?? 0) > (lastCompletedLevelMs ?? 0)) {
            lastCompletedLevelMs = nodeLastPlayedAt;
            lastCompletedLevel = lvlTitle;
          }

          bestLevels.add(
            _BestLevelVm(
              title: lvlTitle,
              stars: bestStars,
              correct: bestCorrect,
              timeMs: bestTimeMs,
            ),
          );
        }

        if ((nodeLastPlayedAt ?? 0) > (lastActivityMs ?? 0)) {
          lastActivityMs = nodeLastPlayedAt;
        }
      }

      final cityMaxStars =
          GameConfig.levelsPerCity * GameConfig.maxStarsPerLevel;
      final cityPct = cityMaxStars == 0
          ? 0
          : ((cityStars / cityMaxStars) * 100).floor().clamp(0, 100);

      cityRows.add(
        _CityRowVm(
          cityName: _cityTitle(cityKey),
          unlocked: cityUnlocked,
          pct: cityPct,
          stars: cityStars,
          maxStars: cityMaxStars,
          completedLevels: cityCompleted,
          totalLevels: GameConfig.levelsPerCity,
          plays: cityPlays,
        ),
      );
    }

    bestLevels.sort((a, b) {
      final byStars = b.stars.compareTo(a.stars);
      if (byStars != 0) return byStars;
      final byCorrect = b.correct.compareTo(a.correct);
      if (byCorrect != 0) return byCorrect;
      final at = a.timeMs ?? 1 << 30;
      final bt = b.timeMs ?? 1 << 30;
      return at.compareTo(bt);
    });

    cityRows.sort((a, b) => a.cityName.compareTo(b.cityName));

    final maxStars = GameConfig.citiesPerCountry *
        GameConfig.levelsPerCity *
        GameConfig.maxStarsPerLevel;
    final totalLevels = GameConfig.citiesPerCountry * GameConfig.levelsPerCity;

    final progressPct = maxStars == 0
        ? 0
        : ((totalStars / maxStars) * 100).floor().clamp(0, 100);
    final avgCorrectPct = levelsWithStats == 0
        ? 0.0
        : (sumBestCorrect / (levelsWithStats * GameConfig.questionsPerLevel)) *
            100;
    final avgAnswerSec = levelsWithBestTime == 0
        ? 0.0
        : (sumAvgAnswerMs / levelsWithBestTime) / 1000.0;
    final firstTryPct =
        completedLevels == 0 ? 0.0 : (firstTryClears / completedLevels) * 100;

    final starsRemaining = (maxStars - totalStars).clamp(0, maxStars);
    final levelsRemaining =
        (totalLevels - completedLevels).clamp(0, totalLevels);

    return _CountryStatsVm(
      countryName: _countryName(widget.countryId),
      progressPct: progressPct,
      totalStars: totalStars,
      maxStars: maxStars,
      completedLevels: completedLevels,
      totalLevels: totalLevels,
      totalPlays: totalPlays,
      avgCorrectPct: avgCorrectPct,
      avgAnswerSec: avgAnswerSec,
      perfectLevels: perfectLevels,
      firstTryClears: firstTryClears,
      firstTryPct: firstTryPct,
      lastCompletedLevel: lastCompletedLevel,
      lastActivityMs: lastActivityMs,
      starsRemaining: starsRemaining,
      levelsRemaining: levelsRemaining,
      cities: cityRows,
      topLevels: bestLevels.take(8).toList(),
    );
  }

  String _countryName(String countryId) {
    switch (countryId) {
      case 'japan':
        return 'Япония';
      case 'egypt':
        return 'Египет';
      case 'france':
        return 'Франция';
      case 'brazil':
        return 'Бразилия';
      case 'norway':
        return 'Норвегия';
      default:
        return countryId;
    }
  }

  String _cityTitle(String cityKey) {
    final normalized = cityKey.replaceAll('_', ' ');
    if (RegExp(r'^city [1-9][0-9]*$').hasMatch(normalized)) {
      return 'Город ${normalized.split(' ').last}';
    }
    return normalized
        .split(' ')
        .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final vm = _vm;
    if (vm == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0E0F12),
        body: SafeArea(
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0E0F12),
        foregroundColor: Colors.white,
        title: Text('${vm.countryName} • Статистика'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          _StatsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Прогресс: ${vm.progressPct}%',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                  ),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: LinearProgressIndicator(
                    value: vm.progressPct / 100,
                    minHeight: 10,
                    backgroundColor: Colors.white12,
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Color(0xFF9BD4FF)),
                  ),
                ),
                const SizedBox(height: 12),
                _kv('Звёзды', '${vm.totalStars}/${vm.maxStars}'),
                _kv('Пройдено уровней',
                    '${vm.completedLevels}/${vm.totalLevels}'),
                _kv('Запусков уровней', '${vm.totalPlays}'),
                _kv('Средний % правильных',
                    '${vm.avgCorrectPct.toStringAsFixed(1)}%'),
                _kv('Среднее время ответа',
                    '${vm.avgAnswerSec.toStringAsFixed(2)}s'),
                _kv('Идеальные уровни (3★)', '${vm.perfectLevels}'),
                _kv('First-try прохождения',
                    '${vm.firstTryClears} (${vm.firstTryPct.toStringAsFixed(1)}%)'),
                _kv('Последний пройденный', vm.lastCompletedLevel ?? '—'),
                _kv('Последняя активность', _fmtDate(vm.lastActivityMs)),
                _kv('До 100% по звёздам', '${vm.starsRemaining}'),
                _kv('До 100% по уровням', '${vm.levelsRemaining}'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Прогресс по городам',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 19,
            ),
          ),
          const SizedBox(height: 8),
          ...vm.cities.map((city) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _StatsCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              city.cityName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 17,
                              ),
                            ),
                          ),
                          Text(
                            city.unlocked ? 'Открыт' : 'Закрыт',
                            style: TextStyle(
                              color: city.unlocked
                                  ? const Color(0xFF94D8A5)
                                  : Colors.white54,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: city.pct / 100,
                          minHeight: 8,
                          backgroundColor: Colors.white10,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            Color(0xFF7F5CFF),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${city.pct}% • ⭐ ${city.stars}/${city.maxStars} • Уровни ${city.completedLevels}/${city.totalLevels} • Запуски ${city.plays}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              )),
          const SizedBox(height: 8),
          const Text(
            'Лучшие результаты по уровням',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 19,
            ),
          ),
          const SizedBox(height: 8),
          _StatsCard(
            child: vm.topLevels.isEmpty
                ? const Text(
                    'Пока нет пройденных уровней',
                    style: TextStyle(color: Colors.white70),
                  )
                : Column(
                    children: vm.topLevels
                        .map((l) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      l.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '⭐${l.stars} • ${l.correct}/${GameConfig.questionsPerLevel} • ${_fmtTime(l.timeMs)}',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ))
                        .toList(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              k,
              style: const TextStyle(
                color: Colors.white70,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            v,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  String _fmtTime(int? ms) {
    if (ms == null || ms <= 0) return '—';
    return '${(ms / 1000).toStringAsFixed(2)}s';
  }

  String _fmtDate(int? ms) {
    if (ms == null || ms <= 0) return '—';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    return '$dd.$mm.${dt.year} $hh:$mi';
  }
}

class _StatsCard extends StatelessWidget {
  final Widget child;

  const _StatsCard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1320),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: child,
    );
  }
}

class _CountryStatsVm {
  final String countryName;
  final int progressPct;
  final int totalStars;
  final int maxStars;
  final int completedLevels;
  final int totalLevels;
  final int totalPlays;
  final double avgCorrectPct;
  final double avgAnswerSec;
  final int perfectLevels;
  final int firstTryClears;
  final double firstTryPct;
  final String? lastCompletedLevel;
  final int? lastActivityMs;
  final int starsRemaining;
  final int levelsRemaining;
  final List<_CityRowVm> cities;
  final List<_BestLevelVm> topLevels;

  const _CountryStatsVm({
    required this.countryName,
    required this.progressPct,
    required this.totalStars,
    required this.maxStars,
    required this.completedLevels,
    required this.totalLevels,
    required this.totalPlays,
    required this.avgCorrectPct,
    required this.avgAnswerSec,
    required this.perfectLevels,
    required this.firstTryClears,
    required this.firstTryPct,
    required this.lastCompletedLevel,
    required this.lastActivityMs,
    required this.starsRemaining,
    required this.levelsRemaining,
    required this.cities,
    required this.topLevels,
  });
}

class _CityRowVm {
  final String cityName;
  final bool unlocked;
  final int pct;
  final int stars;
  final int maxStars;
  final int completedLevels;
  final int totalLevels;
  final int plays;

  const _CityRowVm({
    required this.cityName,
    required this.unlocked,
    required this.pct,
    required this.stars,
    required this.maxStars,
    required this.completedLevels,
    required this.totalLevels,
    required this.plays,
  });
}

class _BestLevelVm {
  final String title;
  final int stars;
  final int correct;
  final int? timeMs;

  const _BestLevelVm({
    required this.title,
    required this.stars,
    required this.correct,
    required this.timeMs,
  });
}
