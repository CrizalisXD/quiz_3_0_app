// Role helpers integration for Quiz.
// Reads unlocked skills from profileSnapshot and provides
// active ability info + passive bonuses for the quiz session.

/// Describes the active skill a player can use during quiz.
class ActiveSkillInfo {
  final String skillId;
  final String name;
  final int usesPerQuiz; // how many times per quiz (default 1, tier4 may be 2)
  final int tier; // 1..4
  final int power; // from tier effect
  final String type; // e.g. 'fifty_fifty', 'extra_time', 'replace_question'

  const ActiveSkillInfo({
    required this.skillId,
    required this.name,
    required this.usesPerQuiz,
    required this.tier,
    required this.power,
    required this.type,
  });
}

/// Passive bonuses aggregated from all unlocked passive skills.
class PassiveBonuses {
  final double timerBonusSec; // extra seconds on timer
  final double xpBonusPct; // extra XP percentage (0.0 = none, 0.1 = +10%)
  final double goldBonusPct; // extra gold percentage

  const PassiveBonuses({
    this.timerBonusSec = 0,
    this.xpBonusPct = 0,
    this.goldBonusPct = 0,
  });
}

class RoleHelpers {
  RoleHelpers._();

  /// Get the active skill info for the player's current role.
  /// Returns null if no active skill is unlocked.
  static ActiveSkillInfo? getActiveSkill(Map<String, dynamic> snap) {
    final roleProgress = (snap['roleProgress'] is Map)
        ? Map<String, dynamic>.from(snap['roleProgress'] as Map)
        : <String, dynamic>{};
    final activeRoleId = roleProgress['activeRoleId'] as String?;
    if (activeRoleId == null) return null;

    final roles = (roleProgress['roles'] is Map)
        ? Map<String, dynamic>.from(roleProgress['roles'] as Map)
        : <String, dynamic>{};
    final roleData = (roles[activeRoleId] is Map)
        ? Map<String, dynamic>.from(roles[activeRoleId] as Map)
        : <String, dynamic>{};

    final skills = (roleData['skills'] is Map)
        ? Map<String, dynamic>.from(roleData['skills'] as Map)
        : <String, dynamic>{};

    // Find the highest-tier unlocked active skill
    ActiveSkillInfo? best;
    for (final entry in skills.entries) {
      final skillId = entry.key;
      final tier = (entry.value is num) ? (entry.value as num).toInt() : 0;
      if (tier <= 0) continue;

      // Active skills have '_act' in their id by convention
      if (!skillId.contains('_act')) continue;

      final power = tier; // tier effect: {power: tier}
      final uses = tier >= 4 ? 2 : 1;

      // Determine skill type from skillId pattern
      final type = _inferSkillType(skillId, activeRoleId);

      if (best == null || tier > best.tier) {
        best = ActiveSkillInfo(
          skillId: skillId,
          name: _skillName(type),
          usesPerQuiz: uses,
          tier: tier,
          power: power,
          type: type,
        );
      }
    }
    return best;
  }

  /// Get aggregated passive bonuses from all unlocked passives.
  static PassiveBonuses getPassives(Map<String, dynamic> snap) {
    final roleProgress = (snap['roleProgress'] is Map)
        ? Map<String, dynamic>.from(snap['roleProgress'] as Map)
        : <String, dynamic>{};
    final activeRoleId = roleProgress['activeRoleId'] as String?;
    if (activeRoleId == null) return const PassiveBonuses();

    final roles = (roleProgress['roles'] is Map)
        ? Map<String, dynamic>.from(roleProgress['roles'] as Map)
        : <String, dynamic>{};
    final roleData = (roles[activeRoleId] is Map)
        ? Map<String, dynamic>.from(roles[activeRoleId] as Map)
        : <String, dynamic>{};

    final skills = (roleData['skills'] is Map)
        ? Map<String, dynamic>.from(roleData['skills'] as Map)
        : <String, dynamic>{};

    double timerBonus = 0;
    double xpBonus = 0;
    double goldBonus = 0;

    for (final entry in skills.entries) {
      final skillId = entry.key;
      final tier = (entry.value is num) ? (entry.value as num).toInt() : 0;
      if (tier <= 0) continue;
      if (skillId.contains('_act')) continue; // skip actives

      final bonus = tier * 5.0; // each tier gives +5% bonus

      // Distribute passives by path convention
      if (skillId.contains('_a_p1')) {
        timerBonus += tier; // +1s per tier
      } else if (skillId.contains('_a_p2')) {
        xpBonus += bonus / 100.0;
      } else if (skillId.contains('_b_p1')) {
        goldBonus += bonus / 100.0;
      } else if (skillId.contains('_b_p2')) {
        xpBonus += bonus / 100.0;
      } else if (skillId.contains('_c_p1')) {
        timerBonus += tier * 0.5;
      } else if (skillId.contains('_c_p2')) {
        goldBonus += bonus / 100.0;
      }
    }

    return PassiveBonuses(
      timerBonusSec: timerBonus,
      xpBonusPct: xpBonus,
      goldBonusPct: goldBonus,
    );
  }

  static String _inferSkillType(String skillId, String roleId) {
    // Path A active → fifty_fifty (enhanced)
    if (skillId.contains('_a_act')) return 'fifty_fifty';
    // Path B active → extra_time
    if (skillId.contains('_b_act')) return 'extra_time';
    // Path C active → shield
    if (skillId.contains('_c_act')) return 'shield';
    return 'fifty_fifty'; // fallback
  }

  static String _skillName(String type) {
    switch (type) {
      case 'fifty_fifty':
        return '50/50';
      case 'extra_time':
        return 'Время';
      case 'shield':
        return 'Щит';
      default:
        return 'Способность';
    }
  }
}

