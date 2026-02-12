// Analytics facade.
// Fires events for key user actions. In MVP, events are printed to console.
// When a real analytics SDK (Firebase Analytics, Amplitude, etc.) is wired,
// just replace the implementation in `_send()`.
//
// Usage:
//   AnalyticsService.instance.logQuizStart(countryId: 'japan', cityId: 'tokyo', level: 1);

import 'package:flutter/foundation.dart';

class AnalyticsService {
  AnalyticsService._();
  static final AnalyticsService instance = AnalyticsService._();

  /// When wired to a real SDK, set this flag to enable remote logging.
  bool remoteEnabled = false;

  // ---- Quiz Events ----

  void logQuizStart({
    required String countryId,
    required String cityId,
    required int level,
    required int attemptIndex,
  }) {
    _send('quiz_start', {
      'country_id': countryId,
      'city_id': cityId,
      'level': level,
      'attempt': attemptIndex,
    });
  }

  void logQuizFinish({
    required String sessionId,
    required String countryId,
    required String cityId,
    required int level,
    required int correctCount,
    required int totalQuestions,
    required int stars,
    required int xpEarned,
    required int goldEarned,
  }) {
    _send('quiz_finish', {
      'session_id': sessionId,
      'country_id': countryId,
      'city_id': cityId,
      'level': level,
      'correct': correctCount,
      'total': totalQuestions,
      'stars': stars,
      'xp': xpEarned,
      'gold': goldEarned,
    });
  }

  void logQuizAbort({required String countryId, required String cityId, required int level}) {
    _send('quiz_abort', {
      'country_id': countryId,
      'city_id': cityId,
      'level': level,
    });
  }

  // ---- Progression Events ----

  void logLevelUp({required int oldLevel, required int newLevel}) {
    _send('level_up', {'old_level': oldLevel, 'new_level': newLevel});
  }

  void logAchievementUnlocked({required String achievementId}) {
    _send('achievement_unlocked', {'achievement_id': achievementId});
  }

  void logAchievementClaimed({required String achievementId}) {
    _send('achievement_claimed', {'achievement_id': achievementId});
  }

  // ---- Economy Events ----

  void logPurchase({required String productId, required String currency, required int amount}) {
    _send('purchase', {'product_id': productId, 'currency': currency, 'amount': amount});
  }

  void logCosmeticUnlock({required String avatarId, required int goldCost}) {
    _send('cosmetic_unlock', {'avatar_id': avatarId, 'gold_cost': goldCost});
  }

  void logEnergyRefill({required String source}) {
    _send('energy_refill', {'source': source});
  }

  // ---- Navigation Events ----

  void logScreenView(String screenName) {
    _send('screen_view', {'screen': screenName});
  }

  // ---- Skill / Role Events ----

  void logSkillUpgrade({required String roleId, required String skillId, required int newTier}) {
    _send('skill_upgrade', {'role_id': roleId, 'skill_id': skillId, 'tier': newTier});
  }

  void logRoleAbilityUsed({required String skillType}) {
    _send('role_ability_used', {'skill_type': skillType});
  }

  void logHelperUsed({required String helperType}) {
    _send('helper_used', {'helper_type': helperType});
  }

  // ---- Internal ----

  void _send(String eventName, Map<String, dynamic> params) {
    if (kDebugMode) {
      debugPrint('[Analytics] $eventName: $params');
    }

    if (remoteEnabled) {
      // TODO: Forward to Firebase Analytics / Amplitude / your backend
      // FirebaseAnalytics.instance.logEvent(name: eventName, parameters: params);
    }
  }
}
