import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/achievements.dart';
import 'package:quiz_3_0_app/core/app_state.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';

class AchievementsScreen extends ConsumerStatefulWidget {
  const AchievementsScreen({super.key});

  static const routeName = '/achievements';

  @override
  ConsumerState<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends ConsumerState<AchievementsScreen> {
  Map<String, dynamic>? _snap;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(StorageKeys.profileSnapshotJson);
    if (raw == null || raw.trim().isEmpty) {
      setState(() {
        _snap = <String, dynamic>{};
        _loading = false;
      });
      return;
    }
    final decoded = jsonDecode(raw);
    Map<String, dynamic> snap = {};
    if (decoded is Map && decoded['profileSnapshot'] is Map) {
      snap = Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
    } else if (decoded is Map) {
      snap = Map<String, dynamic>.from(decoded);
    }
    if (!mounted) return;
    setState(() {
      _snap = snap;
      _loading = false;
    });
  }

  Future<void> _save(Map<String, dynamic> snap) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(StorageKeys.profileSnapshotJson, jsonEncode({'profileSnapshot': snap}));
  }

  Future<void> _claim(String id) async {
    final snap = _snap;
    if (snap == null) return;
    final ok = AchievementsLogic.claim(snap: snap, achievementId: id);
    if (!ok) return;
    await _save(snap);
    if (!mounted) return;
    setState(() => _snap = snap);
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(appStateProvider) == AppState.quizActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
      return const Scaffold(body: SizedBox.shrink());
    }

    if (_loading || _snap == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final progress = AchievementsLogic.load(_snap!);

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.transparent,
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: Image.asset(
            'assets/ui/buttons/back.png',
            width: 32,
            height: 32,
            errorBuilder: (_, __, ___) => const Icon(Icons.arrow_back),
          ),
        ),
        title: const Text('Достижения', style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900)),
        centerTitle: true,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: const Color(0x11000000)),
        ),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: AchievementsCatalog.items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) {
          final def = AchievementsCatalog.items[i];
          final p = progress[def.id]!;
          final value = p.currentValue.clamp(0, def.targetValue);
          final pct = def.targetValue == 0 ? 0.0 : (value / def.targetValue).clamp(0.0, 1.0);
          final status = p.status;
          return _AchievementBlock(
            def: def,
            currentValue: value,
            progress: pct,
            status: status,
            onClaim: status == 'completed' ? () => _claim(def.id) : null,
          );
        },
      ),
    );
  }
}

class _AchievementBlock extends StatelessWidget {
  final AchievementDef def;
  final int currentValue;
  final double progress;
  final String status;
  final VoidCallback? onClaim;

  const _AchievementBlock({
    required this.def,
    required this.currentValue,
    required this.progress,
    required this.status,
    required this.onClaim,
  });

  @override
  Widget build(BuildContext context) {
    final rewardText = _rewardText(def.reward);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x22000000)),
        boxShadow: const [
          BoxShadow(blurRadius: 10, offset: Offset(0, 6), color: Color(0x14000000)),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _IconBadge(asset: def.iconAsset),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(def.title, style: const TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text(def.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.black54)),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 6,
                    backgroundColor: const Color(0xFFE8ECF3),
                    valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF8FC7FF)),
                  ),
                ),
                const SizedBox(height: 6),
                Text('$currentValue/${def.targetValue}', style: const TextStyle(color: Colors.black54)),
                const SizedBox(height: 8),
                _RewardChip(text: rewardText),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _StatusWidget(status: status, onClaim: onClaim),
        ],
      ),
    );
  }

  String _rewardText(AchievementReward reward) {
    if (reward.gold > 0) return '+${reward.gold} gold';
    if (reward.gems > 0) return '+${reward.gems} gems';
    if (reward.energy > 0) return '+${reward.energy} energy';
    return '—';
  }
}

class _IconBadge extends StatelessWidget {
  final String asset;
  const _IconBadge({required this.asset});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: const Color(0xFFF2F4F9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22000000)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Image.asset(
          asset,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const Icon(Icons.emoji_events, color: Colors.black45),
        ),
      ),
    );
  }
}

class _RewardChip extends StatelessWidget {
  final String text;
  const _RewardChip({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F4FA),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x22000000)),
      ),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
    );
  }
}

class _StatusWidget extends StatelessWidget {
  final String status;
  final VoidCallback? onClaim;

  const _StatusWidget({required this.status, required this.onClaim});

  @override
  Widget build(BuildContext context) {
    if (status == 'claimed') {
      return _StatusChip(
        text: 'Получено',
        color: const Color(0xFF6ECF8A),
      );
    }
    if (status == 'completed') {
      return InkWell(
        onTap: onClaim,
        borderRadius: BorderRadius.circular(12),
        child: _StatusChip(
          text: 'Забрать',
          color: const Color(0xFF9B8CFF),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class _StatusChip extends StatelessWidget {
  final String text;
  final Color color;

  const _StatusChip({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
    );
  }
}
