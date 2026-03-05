class AchievementDef {
  final String id;
  final String title;
  final String description;
  final int targetValue;
  final AchievementReward reward;
  final String iconAsset;

  const AchievementDef({
    required this.id,
    required this.title,
    required this.description,
    required this.targetValue,
    required this.reward,
    required this.iconAsset,
  });
}

class AchievementReward {
  final int gold;
  final int gems;
  final int energy;

  const AchievementReward({this.gold = 0, this.gems = 0, this.energy = 0});

  bool get isEmpty => gold <= 0 && gems <= 0 && energy <= 0;
}

class AchievementsCatalog {
  static const List<AchievementDef> items = [
    AchievementDef(
      id: 'answers_25',
      title: 'Разогрев',
      description: 'Ответьте на 25 вопросов.',
      targetValue: 25,
      reward: AchievementReward(gold: 250),
      iconAsset: 'assets/ui/icons/gold.png',
    ),
    AchievementDef(
      id: 'levels_10',
      title: 'Шаг за шагом',
      description: 'Пройдите 10 уровней.',
      targetValue: 10,
      reward: AchievementReward(gold: 300),
      iconAsset: 'assets/ui/icons/gold.png',
    ),
    AchievementDef(
      id: 'stars_30',
      title: 'Звёздный путь',
      description: 'Получите 30 звёзд.',
      targetValue: 30,
      reward: AchievementReward(gems: 5),
      iconAsset: 'assets/ui/icons/diamond.png',
    ),
    AchievementDef(
      id: 'perfect_10',
      title: 'Идеальный уровень',
      description: 'Пройти уровень на 10/10.',
      targetValue: 1,
      reward: AchievementReward(gold: 200),
      iconAsset: 'assets/ui/icons/gold.png',
    ),
    AchievementDef(
      id: 'streak_5',
      title: 'Серия',
      description: 'Сделать серию из 5 правильных.',
      targetValue: 5,
      reward: AchievementReward(energy: 1),
      iconAsset: 'assets/ui/icons/energy.png',
    ),
  ];
}

class AchievementProgress {
  final int currentValue;
  final String status; // in_progress | completed | claimed
  final int? claimedAt;

  const AchievementProgress({
    required this.currentValue,
    required this.status,
    required this.claimedAt,
  });

  Map<String, dynamic> toJson() => {
        'currentValue': currentValue,
        'status': status,
        'claimedAt': claimedAt,
      };

  factory AchievementProgress.fromJson(Map<String, dynamic> j) {
    return AchievementProgress(
      currentValue: (j['currentValue'] as num?)?.toInt() ?? 0,
      status: (j['status'] as String?) ?? 'in_progress',
      claimedAt: (j['claimedAt'] as num?)?.toInt(),
    );
  }
}

class AchievementsLogic {
  static Map<String, AchievementProgress> load(Map<String, dynamic> snap) {
    final raw = (snap['achievements'] is Map)
        ? Map<String, dynamic>.from(snap['achievements'] as Map)
        : <String, dynamic>{};
    final out = <String, AchievementProgress>{};
    for (final def in AchievementsCatalog.items) {
      final node = raw[def.id];
      if (node is Map) {
        out[def.id] = AchievementProgress.fromJson(Map<String, dynamic>.from(node));
      } else {
        out[def.id] = const AchievementProgress(currentValue: 0, status: 'in_progress', claimedAt: null);
      }
    }
    return out;
  }

  static void save(Map<String, dynamic> snap, Map<String, AchievementProgress> progress) {
    snap['achievements'] = {
      for (final e in progress.entries) e.key: e.value.toJson(),
    };
  }

  static void updateFromQuiz({
    required Map<String, dynamic> snap,
    required int correctCount,
    required int totalQuestions,
    required int stars,
    required int maxStreak,
  }) {
    final map = load(snap);

    _inc(map, 'answers_25', totalQuestions);
    _inc(map, 'levels_10', 1);
    _inc(map, 'stars_30', stars);
    if (correctCount >= totalQuestions) {
      _inc(map, 'perfect_10', 1);
    }
    if (maxStreak > 0) {
      _setMax(map, 'streak_5', maxStreak);
    }

    _syncStatuses(map);
    save(snap, map);
  }

  static bool claim({
    required Map<String, dynamic> snap,
    required String achievementId,
  }) {
    final map = load(snap);
    final progress = map[achievementId];
    if (progress == null) return false;
    if (progress.status == 'claimed') return false;
    if (progress.status != 'completed') return false;

    final def = AchievementsCatalog.items.firstWhere((e) => e.id == achievementId);
    _applyReward(snap, def.reward);

    map[achievementId] = AchievementProgress(
      currentValue: progress.currentValue,
      status: 'claimed',
      claimedAt: DateTime.now().millisecondsSinceEpoch,
    );
    save(snap, map);
    return true;
  }

  static void _inc(Map<String, AchievementProgress> map, String id, int delta) {
    final p = map[id] ?? const AchievementProgress(currentValue: 0, status: 'in_progress', claimedAt: null);
    map[id] = AchievementProgress(
      currentValue: p.currentValue + delta,
      status: p.status,
      claimedAt: p.claimedAt,
    );
  }

  static void _setMax(Map<String, AchievementProgress> map, String id, int value) {
    final p = map[id] ?? const AchievementProgress(currentValue: 0, status: 'in_progress', claimedAt: null);
    final next = value > p.currentValue ? value : p.currentValue;
    map[id] = AchievementProgress(
      currentValue: next,
      status: p.status,
      claimedAt: p.claimedAt,
    );
  }

  static void _syncStatuses(Map<String, AchievementProgress> map) {
    for (final def in AchievementsCatalog.items) {
      final p = map[def.id];
      if (p == null) continue;
      if (p.status == 'claimed') continue;
      final status = p.currentValue >= def.targetValue ? 'completed' : 'in_progress';
      map[def.id] = AchievementProgress(
        currentValue: p.currentValue,
        status: status,
        claimedAt: p.claimedAt,
      );
    }
  }

  static void _applyReward(Map<String, dynamic> snap, AchievementReward reward) {
    if (reward.isEmpty) return;
    final economy = (snap['economy'] is Map) ? Map<String, dynamic>.from(snap['economy'] as Map) : <String, dynamic>{};
    final energy = (snap['energy'] is Map) ? Map<String, dynamic>.from(snap['energy'] as Map) : <String, dynamic>{};

    if (reward.gold > 0) {
      final cur = (economy['gold'] as num?)?.toInt() ?? 0;
      economy['gold'] = cur + reward.gold;
    }
    if (reward.gems > 0) {
      final cur = (economy['gems'] as num?)?.toInt() ?? 0;
      economy['gems'] = cur + reward.gems;
    }
    if (reward.energy > 0) {
      final cur = (energy['current'] as num?)?.toInt() ?? 0;
      final max = (energy['max'] as num?)?.toInt() ?? 10;
      energy['current'] = (cur + reward.energy).clamp(0, max);
    }

    snap['economy'] = economy;
    snap['energy'] = energy;
  }
}

// Если этих определений ещё нет — добавить:
class AchievementDefItem {
  final String id;
  final String name;
  final String description;

  const AchievementDefItem({
    required this.id,
    required this.name,
    required this.description,
  });
}

class AchievementDefs {
  static const all = <AchievementDefItem>[
    AchievementDefItem(id: 'first_correct', name: 'Первый верный', description: 'Ответь правильно на первый вопрос'),
    AchievementDefItem(id: 'streak_5', name: 'Серия 5', description: '5 правильных ответов подряд'),
    AchievementDefItem(id: 'streak_10', name: 'Серия 10', description: '10 правильных ответов подряд'),
    AchievementDefItem(id: 'complete_1_level', name: 'Первый уровень', description: 'Пройди 1 уровень'),
    AchievementDefItem(id: 'complete_10_levels', name: '10 уровней', description: 'Пройди 10 уровней'),
    AchievementDefItem(id: 'complete_50_levels', name: '50 уровней', description: 'Пройди 50 уровней'),
    AchievementDefItem(id: 'correct_100', name: '100 ответов', description: '100 правильных ответов'),
    AchievementDefItem(id: 'correct_500', name: '500 ответов', description: '500 правильных ответов'),
    AchievementDefItem(id: 'correct_1000', name: '1000 ответов', description: '1000 правильных ответов'),
  ];
}
