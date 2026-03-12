import 'package:flutter/material.dart';

import 'package:quiz_3_0_app/core/audio/audio_manager.dart';
import 'package:quiz_3_0_app/core/achievements.dart';
import 'package:quiz_3_0_app/core/repositories/profile_repository.dart';
import 'package:quiz_3_0_app/core/transactions/local_transaction_service.dart';
import 'package:quiz_3_0_app/core/widgets/kumo_bottom_nav_bar.dart';
import 'package:quiz_3_0_app/core/widgets/kumo_app_bar.dart';

class AchievementsScreen extends StatefulWidget {
  static const routeName = '/achievements';
  const AchievementsScreen({super.key});

  @override
  State<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends State<AchievementsScreen> {
  final _profileRepo = ProfileRepository.instance;
  final _tx = LocalTransactionService.instance;

  Map<String, AchievementProgress> _progress = <String, AchievementProgress>{};
  bool _loading = true;
  String? _claimingId;

  @override
  void initState() {
    super.initState();
    AudioManager.instance.playBgm(Bgm.home);
    _load();
  }

  Future<void> _load() async {
    final snap = await _profileRepo.loadSnapshot();
    final progress = AchievementsLogic.load(snap);

    if (!mounted) return;
    setState(() {
      _progress = progress;
      _loading = false;
    });
  }

  Future<void> _claim(AchievementDef def) async {
    if (_claimingId != null) return;
    final current = _progress[def.id];
    if (current == null || current.status != 'completed') return;

    setState(() => _claimingId = def.id);

    final eventId =
        'achievement_claim_${def.id}_${DateTime.now().millisecondsSinceEpoch}';

    try {
      final result = await _tx.run<bool>(
        eventId: eventId,
        type: 'achievement_claim',
        sourceKey: def.id,
        payload: {'achievementId': def.id},
        apply: () async {
          final snap = await _profileRepo.loadSnapshot();
          final claimed = AchievementsLogic.claim(
            snap: snap,
            achievementId: def.id,
          );

          if (claimed) {
            await _profileRepo.saveSnapshot(snap);
          }
          return claimed;
        },
      );

      if (result.duplicate) {
        _show('Награда уже была получена');
      } else if (result.value == true) {
        _show('Награда получена');
      } else {
        _show('Награду нельзя получить');
      }

      await _load();
    } catch (_) {
      _show('Ошибка получения награды');
    } finally {
      if (mounted) setState(() => _claimingId = null);
    }
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFFF4F6FA),
        body: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: const KumoAppBar(title: 'Достижения', lightTheme: true),
      body: Stack(
        children: [
          SafeArea(
            top: false,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 132),
              itemCount: AchievementsCatalog.items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, i) {
                final def = AchievementsCatalog.items[i];
                final p = _progress[def.id] ??
                    const AchievementProgress(
                      currentValue: 0,
                      status: 'in_progress',
                      claimedAt: null,
                    );
                final inClaim = _claimingId == def.id;

                return _AchievementCard(
                  def: def,
                  progress: p,
                  loading: inClaim,
                  onClaim: () => _claim(def),
                );
              },
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 18,
            child: KumoBottomNavBar(
              currentIndex: 1,
              onTap: (index) {
                switch (index) {
                  case 0:
                    Navigator.of(context)
                        .pushNamedAndRemoveUntil('/home', (r) => false);
                    break;
                  case 1:
                    break;
                  case 2:
                    Navigator.of(context)
                        .pushNamedAndRemoveUntil('/profile', (r) => false);
                    break;
                  case 3:
                    Navigator.of(context)
                        .pushNamedAndRemoveUntil('/shop', (r) => false);
                    break;
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _AchievementCard extends StatelessWidget {
  final AchievementDef def;
  final AchievementProgress progress;
  final bool loading;
  final VoidCallback onClaim;

  const _AchievementCard({
    required this.def,
    required this.progress,
    required this.loading,
    required this.onClaim,
  });

  @override
  Widget build(BuildContext context) {
    final current = progress.currentValue.clamp(0, def.targetValue);
    final pct = (current / def.targetValue).clamp(0.0, 1.0);
    final completed = progress.status == 'completed';
    final claimed = progress.status == 'claimed';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
              blurRadius: 18, offset: Offset(0, 10), color: Color(0x1A000000)),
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
            child: _rewardIcon(def),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(def.title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text(def.description,
                    style: const TextStyle(
                        color: Color(0xFF6B7080), fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: pct,
                    minHeight: 6,
                    backgroundColor: const Color(0xFFE4E7EF),
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(Color(0xFF6AA9FF)),
                  ),
                ),
                const SizedBox(height: 6),
                Text('$current/${def.targetValue}',
                    style: const TextStyle(
                        color: Color(0xFF6B7080), fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    _rewardChip(def.reward),
                    const Spacer(),
                    if (claimed)
                      const _StatusChip(
                        text: 'Получено',
                        bg: Color(0xFFD9F4E3),
                        fg: Color(0xFF0B7A3C),
                      )
                    else if (completed)
                      _ClaimButton(
                        loading: loading,
                        onTap: loading ? null : onClaim,
                      )
                    else
                      const _StatusChip(
                        text: 'В процессе',
                        bg: Color(0xFFF0F2F7),
                        fg: Color(0xFF6B7080),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _rewardIcon(AchievementDef def) {
    if (def.reward.gems > 0) {
      return const Icon(Icons.diamond, color: Color(0xFFB9007C), size: 30);
    }
    if (def.reward.energy > 0) {
      return const Icon(Icons.bolt, color: Color(0xFF0DAE5B), size: 30);
    }
    return Icon(Icons.circle_outlined, color: Colors.amber.shade700, size: 30);
  }

  Widget _rewardChip(AchievementReward reward) {
    final text = reward.gems > 0
        ? '+${reward.gems} gems'
        : reward.energy > 0
            ? '+${reward.energy} energy'
            : '+${reward.gold} gold';

    final color = reward.gems > 0
        ? const Color(0xFFB9007C)
        : reward.energy > 0
            ? const Color(0xFF0DAE5B)
            : const Color(0xFF444444);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F8),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE0E3EA)),
      ),
      child: Text(
        text,
        style:
            TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 13),
      ),
    );
  }
}

class _ClaimButton extends StatelessWidget {
  final bool loading;
  final VoidCallback? onTap;

  const _ClaimButton({required this.loading, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF7F5CFF),
          borderRadius: BorderRadius.circular(10),
        ),
        child: loading
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : const Text(
                'Забрать',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;

  const _StatusChip({
    required this.text,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(color: fg, fontWeight: FontWeight.w800),
      ),
    );
  }
}
