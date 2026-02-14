import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/core/widgets/kumo_app_bar.dart';
import 'package:quiz_3_0_app/core/achievements.dart';

class AchievementsScreen extends StatefulWidget {
  static const routeName = '/achievements';
  const AchievementsScreen({super.key});

  @override
  State<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends State<AchievementsScreen> {
  Map<String, dynamic> _snap = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(StorageKeys.profileSnapshotJson);
    Map<String, dynamic> snap = {};
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded['profileSnapshot'] is Map) {
          snap = Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
        } else if (decoded is Map) {
          snap = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _snap = snap;
      _loading = false;
    });
  }

  int _totalStars() {
    final progress = _snap['progress'];
    if (progress is! Map) return 0;
    final cities = progress['cities'];
    if (cities is! Map) return 0;
    int sum = 0;
    for (final city in cities.values) {
      if (city is! Map) continue;
      final levels = city['levels'];
      if (levels is! Map) continue;
      for (final v in levels.values) {
        if (v is Map) sum += (v['bestStars'] as num?)?.toInt() ?? 0;
      }
    }
    return sum;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFFF4F6FA),
        body: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    final stats = (_snap['stats'] is Map) ? Map<String, dynamic>.from(_snap['stats'] as Map) : {};
    final totalCorrect = (stats['totalCorrect'] as num?)?.toInt() ?? 0;
    final levelsCompleted = (stats['levelsCompleted'] as num?)?.toInt() ?? 0;
    final bestStreak = (stats['bestStreak'] as num?)?.toInt() ?? 0;
    final stars = _totalStars();

    final items = <_AchView>[
      _AchView(
        title: 'Разогрев',
        desc: 'Ответьте на 25 вопросов.',
        progress: totalCorrect,
        target: 25,
        reward: '+250 gold',
        icon: Icons.circle_outlined,
        rewardColor: const Color(0xFF444444),
      ),
      _AchView(
        title: 'Шаг за шагом',
        desc: 'Пройдите 10 уровней.',
        progress: levelsCompleted,
        target: 10,
        reward: '+300 gold',
        icon: Icons.circle_outlined,
        rewardColor: const Color(0xFF444444),
      ),
      _AchView(
        title: 'Звёздный путь',
        desc: 'Получите 30 звёзд.',
        progress: stars,
        target: 30,
        reward: '+5 gems',
        icon: Icons.diamond,
        rewardColor: const Color(0xFFB9007C),
      ),
      _AchView(
        title: 'Идеальный уровень',
        desc: 'Пройти уровень на 10/10.',
        progress: 0,
        target: 1,
        reward: '+200 gold',
        icon: Icons.circle_outlined,
        rewardColor: const Color(0xFF444444),
      ),
      _AchView(
        title: 'Серия',
        desc: 'Сделать серию из 5 правильных.',
        progress: bestStreak,
        target: 5,
        reward: '+1 energy',
        icon: Icons.bolt,
        rewardColor: const Color(0xFF0DAE5B),
      ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF4F6FA),
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.undo, color: Colors.redAccent),
        ),
        centerTitle: true,
        title: const Text('Достижения', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
      ),
      body: SafeArea(
        top: false,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, i) => _AchievementCard(view: items[i]),
        ),
      ),
    );
  }
}

class _AchView {
  final String title;
  final String desc;
  final int progress;
  final int target;
  final String reward;
  final IconData icon;
  final Color rewardColor;

  _AchView({
    required this.title,
    required this.desc,
    required this.progress,
    required this.target,
    required this.reward,
    required this.icon,
    required this.rewardColor,
  });
}

class _AchievementCard extends StatelessWidget {
  final _AchView view;
  const _AchievementCard({required this.view});

  @override
  Widget build(BuildContext context) {
    final pct = (view.progress / view.target).clamp(0.0, 1.0);
    final achieved = view.progress >= view.target;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(blurRadius: 18, offset: Offset(0, 10), color: Color(0x1A000000)),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: const Color(0xFFF3F4F8),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(view.icon, color: achieved ? Colors.orange : Colors.amber.shade700, size: 30),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(view.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text(view.desc, style: const TextStyle(color: Color(0xFF6B7080), fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: pct,
                    minHeight: 6,
                    backgroundColor: const Color(0xFFE4E7EF),
                    valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF6AA9FF)),
                  ),
                ),
                const SizedBox(height: 6),
                Text('${view.progress}/${view.target}',
                    style: const TextStyle(color: Color(0xFF6B7080), fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F8),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE0E3EA)),
                  ),
                  child: Text(
                    view.reward,
                    style: TextStyle(
                      color: view.rewardColor,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
