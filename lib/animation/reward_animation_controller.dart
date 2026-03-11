import 'dart:async';

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:quiz_3_0_app/models/reward_result.dart';

class RewardAnimationController extends ChangeNotifier {
  final RewardResult reward;

  RewardAnimationController({required this.reward});

  Timer? _countTimer;

  int shownGold = 0;
  int shownXp = 0;

  bool pulseRewardRows = false;
  bool hudGoldPop = false;
  bool hudXpGlow = false;
  double xpFill = 0;

  int goldFlightTick = 0;
  int xpFlightTick = 0;

  static const int _countupMs = 550;

  void start() {
    Future<void>.delayed(const Duration(milliseconds: 90), () {
      pulseRewardRows = true;
      notifyListeners();
    });

    Future<void>.delayed(const Duration(milliseconds: 150), _startCountUp);

    Future<void>.delayed(const Duration(milliseconds: 360), () {
      goldFlightTick += 1;
      xpFlightTick += 1;
      notifyListeners();
    });

    Future<void>.delayed(const Duration(milliseconds: 640), () {
      hudGoldPop = true;
      hudXpGlow = true;
      notifyListeners();
      HapticFeedback.lightImpact();
    });

    Future<void>.delayed(const Duration(milliseconds: 760), () {
      xpFill = 1;
      notifyListeners();
    });

    Future<void>.delayed(const Duration(milliseconds: 1100), () {
      pulseRewardRows = false;
      hudGoldPop = false;
      notifyListeners();
    });
  }

  void _startCountUp() {
    _countTimer?.cancel();
    final start = DateTime.now().millisecondsSinceEpoch;
    _countTimer = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final t = ((now - start) / _countupMs).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(t);
      shownGold = (reward.rewardGold * eased).round();
      shownXp = (reward.rewardXp * eased).round();
      notifyListeners();
      if (t >= 1) {
        timer.cancel();
        shownGold = reward.rewardGold;
        shownXp = reward.rewardXp;
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _countTimer?.cancel();
    super.dispose();
  }
}
