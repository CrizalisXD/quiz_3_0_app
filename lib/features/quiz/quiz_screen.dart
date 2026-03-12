import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:quiz_3_0_app/core/achievements.dart';
import 'package:quiz_3_0_app/core/analytics/analytics_service.dart';
import 'package:quiz_3_0_app/core/app_state.dart';
import 'package:quiz_3_0_app/core/audio/audio_manager.dart';
import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/event_log.dart';
import 'package:quiz_3_0_app/core/leveling.dart';
import 'package:quiz_3_0_app/core/quiz/retry_question_policy.dart';
import 'package:quiz_3_0_app/core/repositories/quiz_repository.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/core/utils/role_helpers.dart';

class QuizScreen extends ConsumerStatefulWidget {
  static const routeName = '/quiz';

  const QuizScreen({super.key});

  @override
  ConsumerState<QuizScreen> createState() => _QuizScreenState();
}

/// ------------------------------------------------------------
/// Data contracts (MVP)
/// ------------------------------------------------------------

class QuizScreenArgs {
  final String countryId;
  final String cityId;
  final int levelIndex; // 1..5
  final int attemptIndex; // plays before this attempt (0 = first clear)
  final String playerId; // serverUserId|guestLocalId|local

  /// Whether this is a retry (attemptIndex > 0).
  bool get isRetry => attemptIndex > 0;

  const QuizScreenArgs({
    required this.countryId,
    required this.cityId,
    required this.levelIndex,
    required this.attemptIndex,
    required this.playerId,
  });

  static QuizScreenArgs? parse(Object? raw) {
    if (raw is QuizScreenArgs) return raw;
    if (raw is Map) {
      final m = raw.cast<String, dynamic>();
      final countryId = m['countryId'] as String?;
      final cityId = m['cityId'] as String?;
      final levelIndex = (m['levelIndex'] as num?)?.toInt();
      final attemptIndex = (m['attemptIndex'] as num?)?.toInt() ?? 0;
      final playerId = (m['playerId'] as String?) ?? 'local';
      if (countryId == null || cityId == null || levelIndex == null)
        return null;
      return QuizScreenArgs(
        countryId: countryId,
        cityId: cityId,
        levelIndex: levelIndex,
        attemptIndex: attemptIndex,
        playerId: playerId,
      );
    }
    return null;
  }
}

class QuestionDef {
  final String questionId;
  final String prompt;
  final List<AnswerDef> answers; // 1 correct + 3 wrong (source order)
  final String fact;
  final int timeSec;

  const QuestionDef({
    required this.questionId,
    required this.prompt,
    required this.answers,
    required this.fact,
    required this.timeSec,
  });
}

class AnswerDef {
  final String text;
  final bool correct;
  const AnswerDef({required this.text, required this.correct});
}

class QuizAnswerLog {
  final String questionId;
  final int? selectedIndex; // 0..3 (DISPLAY index), null if timeout
  final bool isCorrect;
  final int timeSpentMs;
  final bool timedOut;

  const QuizAnswerLog({
    required this.questionId,
    required this.selectedIndex,
    required this.isCorrect,
    required this.timeSpentMs,
    required this.timedOut,
  });

  Map<String, dynamic> toJson() => {
        'questionId': questionId,
        'selectedIndex': selectedIndex,
        'isCorrect': isCorrect,
        'timeSpentMs': timeSpentMs,
        'timedOut': timedOut,
      };
}

class QuizSession {
  final String sessionId;
  final String cityId;
  final int levelIndex;
  final int questionCount;
  final int timePerQuestionSec;
  final List<String> questionIds;
  final int seed;
  final Map<String, List<int>>
      answerOrder; // questionId -> [origIdx,...] length=4
  final int startedAtMs;
  final String state; // active|finished

  const QuizSession({
    required this.sessionId,
    required this.cityId,
    required this.levelIndex,
    required this.questionCount,
    required this.timePerQuestionSec,
    required this.questionIds,
    required this.seed,
    required this.answerOrder,
    required this.startedAtMs,
    required this.state,
  });

  Map<String, dynamic> toJson() => {
        'sessionId': sessionId,
        'cityId': cityId,
        'levelIndex': levelIndex,
        'questionCount': questionCount,
        'timePerQuestionSec': timePerQuestionSec,
        'questionIds': questionIds,
        'seed': seed,
        'answerOrder': answerOrder,
        'startedAt': startedAtMs,
        'state': state,
      };
}

/// ------------------------------------------------------------
/// fallback-пул, чтобы приложение не падало пока assets/question_bank не готовы
/// ------------------------------------------------------------
List<QuestionDef> _buildFallbackPoolForCity(String cityId) {
  return List.generate(30, (i) {
    final qid = 'q_${cityId}_$i';
    return QuestionDef(
      questionId: qid,
      prompt: '[$cityId] Вопрос ${i + 1}: выберите правильный вариант.',
      answers: [
        const AnswerDef(text: 'Правильный ответ', correct: true),
        AnswerDef(text: 'Неверный A ($i)', correct: false),
        AnswerDef(text: 'Неверный B ($i)', correct: false),
        AnswerDef(text: 'Неверный C ($i)', correct: false),
      ],
      fact: 'Факт к вопросу ${i + 1}.',
      timeSec: 20,
    );
  });
}

/// ------------------------------------------------------------
/// Question bank (assets + LocalOnly no-repeat-until-exhausted)
/// ------------------------------------------------------------
class _QBankKeys {
  static String usedCountry(String countryId) =>
      'localStorage.qbank.used.$countryId';
  static String activeSession(String countryId, String cityId, int level) =>
      'localStorage.qsession.active.$countryId.$cityId.$level';
  static String lastQuestions(String countryId, String cityId, int level) =>
      'localStorage.qsession.last.$countryId.$cityId.$level';
}

class _BankQuestion {
  final String id;
  final String question;
  final List<AnswerDef> answers;
  final int timeSec;
  final String fact;

  _BankQuestion({
    required this.id,
    required this.question,
    required this.answers,
    required this.timeSec,
    required this.fact,
  });

  factory _BankQuestion.fromJson(Map<String, dynamic> j) {
    final answersRaw = (j['answers'] as List? ?? const []);
    return _BankQuestion(
      id: (j['id'] as String?) ?? (j['questionId'] as String?) ?? '',
      question: (j['question'] as String?) ?? (j['prompt'] as String?) ?? '',
      answers: answersRaw
          .map((e) => Map<String, dynamic>.from(e as Map))
          .map((a) => AnswerDef(
              text: (a['text'] as String?) ?? '',
              correct: a['correct'] == true))
          .toList(),
      timeSec: (j['timeSec'] as num?)?.toInt() ?? 20,
      fact: (j['fact'] as String?) ?? '',
    );
  }

  QuestionDef toQuestionDef() => QuestionDef(
        questionId: id,
        prompt: question,
        answers: answers,
        fact: fact,
        timeSec: timeSec,
      );
}

class _QSession {
  final int seed;
  final List<String> issuedIds;

  _QSession({required this.seed, required this.issuedIds});

  Map<String, dynamic> toJson() => {'seed': seed, 'issuedIds': issuedIds};

  static _QSession fromJson(Map<String, dynamic> j) => _QSession(
        seed: (j['seed'] as num?)?.toInt() ?? 0,
        issuedIds: (j['issuedIds'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
}

class _QuestionBankService {
  Future<SharedPreferences> get _prefs async => SharedPreferences.getInstance();

  int _stableHash32(String s) {
    const int fnvPrime = 0x01000193;
    int hash = 0x811C9DC5;
    for (final c in s.codeUnits) {
      hash ^= c;
      hash = (hash * fnvPrime) & 0xFFFFFFFF;
    }
    return hash;
  }

  List<T> _pickDeterministic<T>(List<T> list, int seed, int n) {
    final r = Random(seed);
    final copy = List<T>.from(list);
    for (int i = copy.length - 1; i > 0; i--) {
      final j = r.nextInt(i + 1);
      final tmp = copy[i];
      copy[i] = copy[j];
      copy[j] = tmp;
    }
    return copy.take(n).toList();
  }

  Future<List<_BankQuestion>> loadCountryBank(String countryId) async {
    final raw = await rootBundle
        .loadString('assets/content/question_bank/$countryId.json');
    final decoded = jsonDecode(raw);
    final obj = decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{};
    final arr = (obj['questions'] as List? ?? const []);
    return arr
        .map((e) => _BankQuestion.fromJson(Map<String, dynamic>.from(e as Map)))
        .where((q) {
      // минимальная валидация
      if (q.id.isEmpty) return false;
      if (q.question.trim().isEmpty) return false;
      if (q.answers.length != 4) return false;
      if (q.answers.where((a) => a.correct).length != 1) return false;
      return true;
    }).toList();
  }

  Future<Set<String>> _readUsedSet(String countryId) async {
    final p = await _prefs;
    final list =
        p.getStringList(_QBankKeys.usedCountry(countryId)) ?? const <String>[];
    return list.toSet();
  }

  Future<void> _writeUsedSet(String countryId, Set<String> used) async {
    final p = await _prefs;
    await p.setStringList(_QBankKeys.usedCountry(countryId), used.toList());
  }

  Future<List<String>> _readLastQuestions(
    String countryId,
    String cityId,
    int level,
  ) async {
    final p = await _prefs;
    return p.getStringList(
            _QBankKeys.lastQuestions(countryId, cityId, level)) ??
        const <String>[];
  }

  Future<void> _writeLastQuestions(
    String countryId,
    String cityId,
    int level,
    List<String> ids,
  ) async {
    final p = await _prefs;
    await p.setStringList(
        _QBankKeys.lastQuestions(countryId, cityId, level), ids);
  }

  Future<_QSession> _getOrCreateSession({
    required String countryId,
    required String cityId,
    required int level,
    required int seed,
  }) async {
    final p = await _prefs;
    final key = _QBankKeys.activeSession(countryId, cityId, level);
    final raw = p.getString(key);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        return _QSession.fromJson(Map<String, dynamic>.from(jsonDecode(raw)));
      } catch (_) {}
    }
    final sess = _QSession(seed: seed, issuedIds: []);
    await p.setString(key, jsonEncode(sess.toJson()));
    return sess;
  }

  Future<void> _saveSession(
      String countryId, String cityId, int level, _QSession session) async {
    final p = await _prefs;
    await p.setString(_QBankKeys.activeSession(countryId, cityId, level),
        jsonEncode(session.toJson()));
  }

  Future<void> clearLevelSession(
      String countryId, String cityId, int level) async {
    final p = await _prefs;
    await p.remove(_QBankKeys.activeSession(countryId, cityId, level));
  }

  Future<List<QuestionDef>> getLevelQuestions({
    required QuizScreenArgs args,
    int questionsPerLevel = 10,
    bool markUsedImmediately = true,
  }) async {
    final bank = await loadCountryBank(args.countryId);
    var used = await _readUsedSet(args.countryId);

    final seed = _stableHash32(
        '${args.playerId}:${args.countryId}:${args.cityId}:${args.levelIndex}:${args.attemptIndex}');
    final session = await _getOrCreateSession(
      countryId: args.countryId,
      cityId: args.cityId,
      level: args.levelIndex,
      seed: seed,
    );

    // рестарт уровня -> тот же набор
    if (session.issuedIds.isNotEmpty) {
      final byId = {for (final q in bank) q.id: q};
      return session.issuedIds
          .map((id) => byId[id])
          .whereType<_BankQuestion>()
          .take(questionsPerLevel)
          .map((q) => q.toQuestionDef())
          .toList();
    }

    // no_repeat_until_exhausted
    List<_BankQuestion> fresh =
        bank.where((q) => !used.contains(q.id)).toList();
    if (fresh.length < questionsPerLevel) {
      used = <String>{};
      await _writeUsedSet(args.countryId, used);
      fresh = bank;
    }

    final lastIds = await _readLastQuestions(
      args.countryId,
      args.cityId,
      args.levelIndex,
    );

    List<_BankQuestion> picked;
    if (args.isRetry && lastIds.isNotEmpty) {
      final selection = RetryQuestionPolicy.pick<_BankQuestion>(
        preferredPool: fresh,
        fullPool: bank,
        blockedIds: lastIds.toSet(),
        questionCount: questionsPerLevel,
        minNewCount: 5,
        seed: seed,
        idOf: (q) => q.id,
      );
      picked = selection.selected;
    } else {
      picked = _pickDeterministic(fresh, seed, questionsPerLevel);
    }

    session.issuedIds.addAll(picked.map((q) => q.id));
    await _saveSession(args.countryId, args.cityId, args.levelIndex, session);
    await _writeLastQuestions(
      args.countryId,
      args.cityId,
      args.levelIndex,
      session.issuedIds.take(questionsPerLevel).toList(),
    );

    if (markUsedImmediately) {
      used.addAll(session.issuedIds);
      await _writeUsedSet(args.countryId, used);
    }

    return picked.map((q) => q.toQuestionDef()).toList();
  }
}

/// ------------------------------------------------------------
/// Session factory (seed, 10 вопросов, answerOrder, retry anti-repeat)
/// ------------------------------------------------------------
class _QuizSessionFactory {
  static const int questionCount = GameConfig.questionsPerLevel;
  static const int timePerQuestionSec = GameConfig.timePerQuestionSec;

  static List<int> _perm4(Random r) {
    final a = [0, 1, 2, 3];
    for (int i = a.length - 1; i > 0; i--) {
      final j = r.nextInt(i + 1);
      final tmp = a[i];
      a[i] = a[j];
      a[j] = tmp;
    }
    return a;
  }
}

/// ------------------------------------------------------------
/// UI state machine
/// ------------------------------------------------------------
enum _QState { awaitingAnswer, answered, answeredByTimeout }

class _QuizScreenState extends ConsumerState<QuizScreen>
    with WidgetsBindingObserver {
  static const double _questionCardFixedHeight = 200;
  static const List<String> _roleIds = <String>[
    'explorer',
    'scientist',
    'adventurer',
    'time_traveler',
  ];

  QuizScreenArgs? _args;

  late List<QuestionDef> _pool; // was final; теперь заполняем из банка
  final _QuestionBankService _qbank = _QuestionBankService(); // NEW

  QuizSession? _session;

  int _idx = 0;
  int _remainingSec = _QuizSessionFactory.timePerQuestionSec;
  Timer? _timer;
  Timer? _autoNextTimer;

  _QState _state = _QState.awaitingAnswer;
  int? _selectedDisplayIndex; // 0..3
  int _questionStartedAtMs = 0;
  final List<QuizAnswerLog> _answersLog = [];
  final Set<int> _disabledDisplayOptions = <int>{};
  int _helperUsesRemaining = 1;

  // FIX #5: Role-specific active skill and passives
  ActiveSkillInfo? _activeSkill;
  PassiveBonuses _passiveBonuses = const PassiveBonuses();
  int _roleAbilityUsesRemaining = 0;
  bool _shieldActive = false;

  // NEW: авто-переход после timeout, чтобы не дергать несколько раз
  bool _autoNextScheduled = false;

  // FIX #2: idempotency — prevent double finish
  bool _finished = false;
  bool _exiting = false;
  bool _pauseDialogOpen = false;
  bool _initStarted = false;

  // FIX #3: track paused-by-lifecycle
  bool _pausedByLifecycle = false;

  // --- NEW: reward + persistence helpers (LocalOnly MVP) ---
  Future<Map<String, dynamic>> _readProfileSnapshot() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(StorageKeys.profileSnapshotJson);
    if (raw == null || raw.trim().isEmpty) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final snap = <String, dynamic>{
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
      await p.setString(StorageKeys.profileSnapshotJson,
          jsonEncode({'profileSnapshot': snap}));
      return snap;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['profileSnapshot'] is Map) {
        return Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
      }
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return <String, dynamic>{};
  }

  Future<void> _writeProfileSnapshot(Map<String, dynamic> snap) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        StorageKeys.profileSnapshotJson, jsonEncode({'profileSnapshot': snap}));
    if (snap['roleProgress'] is Map) {
      await p.setString(
          StorageKeys.roleProgressJson, jsonEncode(snap['roleProgress']));
    }
  }

  Map<String, dynamic> _ensureRoleProgress(Map<String, dynamic> snap) {
    final rpMap = (snap['roleProgress'] is Map)
        ? Map<String, dynamic>.from(snap['roleProgress'] as Map)
        : <String, dynamic>{};
    final roles = (rpMap['roles'] is Map)
        ? Map<String, dynamic>.from(rpMap['roles'] as Map)
        : <String, dynamic>{};

    for (final roleId in _roleIds) {
      roles.putIfAbsent(
        roleId,
        () => <String, dynamic>{
          'roleLevel': 1,
          'skillPoints': 0,
          'paths': <String, dynamic>{
            'A': <String, dynamic>{},
            'B': <String, dynamic>{},
            'C': <String, dynamic>{},
          },
        },
      );
    }

    var activeRoleId = rpMap['activeRoleId'] as String?;
    if (activeRoleId == null || !roles.containsKey(activeRoleId)) {
      final character = (snap['character'] is Map)
          ? Map<String, dynamic>.from(snap['character'] as Map)
          : <String, dynamic>{};
      final fromCharacter = character['roleId'] as String?;
      activeRoleId =
          roles.containsKey(fromCharacter) ? fromCharacter : _roleIds.first;
    }

    rpMap['activeRoleId'] = activeRoleId;
    rpMap['roles'] = roles;
    snap['roleProgress'] = rpMap;
    return rpMap;
  }

  double _retryMultiplier(int attemptIndex) {
    if (attemptIndex <= 0) return 1.0; // 100%
    if (attemptIndex == 1) return 0.4; // 40%
    return 0.1; // 10%
  }

  int _maxCorrectStreak() {
    int best = 0;
    int cur = 0;
    for (final a in _answersLog) {
      if (a.isCorrect) {
        cur += 1;
        if (cur > best) best = cur;
      } else {
        cur = 0;
      }
    }
    return best;
  }

  double _performanceMultiplier() {
    // Economy Formulas — DEFAULT (MVP)
    final correct = _answersLog.where((a) => a.isCorrect).length;
    final accuracy =
        (correct / _QuizSessionFactory.questionCount).clamp(0.0, 1.0);

    double accuracyMultiplier;
    if (accuracy < 0.5) {
      accuracyMultiplier = 0.6;
    } else if (accuracy < 0.7) {
      accuracyMultiplier = 0.8;
    } else if (accuracy < 0.9) {
      accuracyMultiplier = 1.0;
    } else if (accuracy < 1.0) {
      accuracyMultiplier = 1.2;
    } else {
      accuracyMultiplier = 1.4;
    }

    final avgMs = _answersLog.isEmpty
        ? (_QuizSessionFactory.timePerQuestionSec * 1000).toDouble()
        : _answersLog.map((e) => e.timeSpentMs).fold<int>(0, (a, b) => a + b) /
            _answersLog.length;
    final avgSec = avgMs / 1000.0;
    double speedBonus;
    if (avgSec <= 5) {
      speedBonus = 0.1;
    } else if (avgSec <= 10) {
      speedBonus = 0.05;
    } else {
      speedBonus = 0.0;
    }

    final streak = _maxCorrectStreak();
    final streakBonus =
        ((streak / _QuizSessionFactory.questionCount) * 0.1).clamp(0.0, 0.1);

    final m = accuracyMultiplier + speedBonus + streakBonus;
    return m.clamp(0.5, 1.5);
  }

  double _roleMultiplier(Map<String, dynamic> snap) {
    final roleProgress = (snap['roleProgress'] is Map)
        ? Map<String, dynamic>.from(snap['roleProgress'] as Map)
        : <String, dynamic>{};
    final activeRoleId = roleProgress['activeRoleId'] as String?;
    final roles = (roleProgress['roles'] is Map)
        ? Map<String, dynamic>.from(roleProgress['roles'] as Map)
        : <String, dynamic>{};
    if (activeRoleId == null || roles.isEmpty || roles[activeRoleId] is! Map)
      return 1.0;
    final activeRole = Map<String, dynamic>.from(roles[activeRoleId] as Map);
    final roleLevel = (activeRole['roleLevel'] as num?)?.toInt() ?? 0;

    if (roleLevel >= 10) return 1.2;
    if (roleLevel >= 5) return 1.15;
    if (roleLevel > 0) return 1.1;
    return 1.0;
  }

  int _starsForCorrect(int correct) {
    if (correct == _QuizSessionFactory.questionCount) return 3;
    if (correct >= 8) return 2;
    if (correct >= 5) return 1;
    return 0;
  }

  int _applyDailyXpBonus({
    required Map<String, dynamic> snap,
    required int stars,
  }) {
    final today = _todayKey();
    final daily = (snap['daily'] is Map)
        ? Map<String, dynamic>.from(snap['daily'] as Map)
        : <String, dynamic>{};

    if (daily['date'] != today) {
      daily['date'] = today;
      daily['progress'] = {
        'levelsCompleted': 0,
        'starsEarned': 0,
        'levelsWith3Stars': 0,
      };
      daily['claimed'] = {
        'daily1': false,
        'daily2': false,
        'daily3': false,
      };
    }

    final progress = (daily['progress'] is Map)
        ? Map<String, dynamic>.from(daily['progress'] as Map)
        : <String, dynamic>{};
    final claimed = (daily['claimed'] is Map)
        ? Map<String, dynamic>.from(daily['claimed'] as Map)
        : <String, dynamic>{};

    progress['levelsCompleted'] =
        (progress['levelsCompleted'] as num? ?? 0).toInt() + 1;
    progress['starsEarned'] =
        (progress['starsEarned'] as num? ?? 0).toInt() + stars;
    if (stars == 3) {
      progress['levelsWith3Stars'] =
          (progress['levelsWith3Stars'] as num? ?? 0).toInt() + 1;
    }

    int bonus = 0;
    if (!(claimed['daily1'] == true) &&
        (progress['levelsCompleted'] as num? ?? 0) >= 3) {
      bonus += 150;
      claimed['daily1'] = true;
    }
    if (!(claimed['daily2'] == true) &&
        (progress['starsEarned'] as num? ?? 0) >= 6) {
      bonus += 200;
      claimed['daily2'] = true;
    }
    if (!(claimed['daily3'] == true) &&
        (progress['levelsWith3Stars'] as num? ?? 0) >= 1) {
      bonus += 150;
      claimed['daily3'] = true;
    }

    daily['progress'] = progress;
    daily['claimed'] = claimed;
    snap['daily'] = daily;
    return bonus;
  }

  String _todayKey() {
    final now = DateTime.now();
    final mm = now.month.toString().padLeft(2, '0');
    final dd = now.day.toString().padLeft(2, '0');
    return '${now.year}-$mm-$dd';
  }

  /// FIX #2: Write stars/progress directly into the profileSnapshot map
  /// so that Home and Profile screens read from the same location.
  void _syncProgressInSnapshot({
    required Map<String, dynamic> snap,
    required String countryId,
    required String cityId,
    required int levelIndex,
    required int correctCount,
    required int totalTimeMs,
    required int attemptIndex,
    required int finishedAtMs,
  }) {
    snap['progress'] ??= <String, dynamic>{};
    final progress = (snap['progress'] is Map)
        ? Map<String, dynamic>.from(snap['progress'] as Map)
        : <String, dynamic>{};
    progress['cities'] ??= <String, dynamic>{};
    final cities = (progress['cities'] is Map)
        ? Map<String, dynamic>.from(progress['cities'] as Map)
        : <String, dynamic>{};

    final city = (cities[cityId] is Map)
        ? Map<String, dynamic>.from(cities[cityId] as Map)
        : <String, dynamic>{};
    city['isUnlocked'] ??= true;
    city['levels'] ??= <String, dynamic>{};

    final levels = (city['levels'] is Map)
        ? Map<String, dynamic>.from(city['levels'] as Map)
        : <String, dynamic>{};
    final lvlKey = levelIndex.toString();
    final prev = (levels[lvlKey] is Map)
        ? Map<String, dynamic>.from(levels[lvlKey] as Map)
        : <String, dynamic>{};

    final prevBestStars = (prev['bestStars'] as num?)?.toInt() ?? 0;
    final prevBestCorrect = (prev['bestCorrect'] as num?)?.toInt() ?? 0;
    final prevBestTime = (prev['bestTimeMs'] as num?)?.toInt();
    final nextBestStars = max(prevBestStars, _starsForCorrect(correctCount));

    final nextNode = <String, dynamic>{
      'bestStars': nextBestStars,
      'bestCorrect': max(prevBestCorrect, correctCount),
      'bestTimeMs':
          (prevBestTime == null) ? totalTimeMs : min(prevBestTime, totalTimeMs),
      'plays': ((prev['plays'] as num?)?.toInt() ?? 0),
      'lastPlayedAt': finishedAtMs,
    };
    final prevFirstClearAttempt =
        (prev['firstClearAttemptIndex'] as num?)?.toInt();
    if (prevFirstClearAttempt != null) {
      nextNode['firstClearAttemptIndex'] = prevFirstClearAttempt;
    } else if (prevBestStars == 0 && nextBestStars > 0) {
      nextNode['firstClearAttemptIndex'] = attemptIndex;
      nextNode['firstClearAt'] = finishedAtMs;
    } else if (prev['firstClearAt'] != null) {
      nextNode['firstClearAt'] = prev['firstClearAt'];
    }

    levels[lvlKey] = nextNode;

    // Recompute completionPct
    int sumStars = 0;
    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      final node = levels['$i'];
      sumStars +=
          (node is Map) ? ((node['bestStars'] as num?)?.toInt() ?? 0) : 0;
    }
    final maxStars = GameConfig.levelsPerCity * GameConfig.maxStarsPerLevel;
    sumStars = sumStars.clamp(0, maxStars);
    city['completionPct'] = (sumStars == maxStars)
        ? 100
        : ((sumStars / maxStars) * 100.0).floor().clamp(0, 99);

    city['levels'] = levels;
    city['lastPlayedAt'] = finishedAtMs;
    cities[cityId] = city;
    progress['cities'] = cities;
    snap['progress'] = progress;
  }

  Future<void> _updateCountryProgressOnFinish({
    required String countryId,
    required String cityId,
    required int levelIndex,
    required int correctCount,
    required int totalTimeMs,
    required int attemptIndex,
    required int finishedAtMs,
  }) async {
    final p = await SharedPreferences.getInstance();
    final key = 'progress.$countryId';
    final raw = p.getString(key);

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

    final city = (cities[cityId] is Map)
        ? Map<String, dynamic>.from(cities[cityId] as Map)
        : <String, dynamic>{};
    city['isUnlocked'] ??= (cityId == 'city_1'); // минимальный fallback
    city['levels'] ??= <String, dynamic>{};

    final levels = (city['levels'] is Map)
        ? Map<String, dynamic>.from(city['levels'] as Map)
        : <String, dynamic>{};
    final lvlKey = levelIndex.toString();
    final prev = (levels[lvlKey] is Map)
        ? Map<String, dynamic>.from(levels[lvlKey] as Map)
        : <String, dynamic>{};

    final prevBestCorrect = (prev['bestCorrect'] as num?)?.toInt() ?? 0;
    final prevBestStars = (prev['bestStars'] as num?)?.toInt() ?? 0;
    final prevBestTime = (prev['bestTimeMs'] as num?)?.toInt();
    final prevFirstClearAttempt =
        (prev['firstClearAttemptIndex'] as num?)?.toInt();

    final nextBestCorrect = max(prevBestCorrect, correctCount);
    final nextBestStars = max(prevBestStars, _starsForCorrect(correctCount));

    // время: меньше = лучше
    final nextBestTime =
        (prevBestTime == null) ? totalTimeMs : min(prevBestTime, totalTimeMs);

    final nextNode = <String, dynamic>{
      'bestStars': nextBestStars,
      'bestCorrect': nextBestCorrect,
      'bestTimeMs': nextBestTime,
      // plays уже инкрементируется в LevelScreen (мы не трогаем)
      'plays': (prev['plays'] as num?)?.toInt() ?? 0,
      'lastPlayedAt': finishedAtMs,
    };
    if (prevFirstClearAttempt != null) {
      nextNode['firstClearAttemptIndex'] = prevFirstClearAttempt;
    } else if (prevBestStars == 0 && nextBestStars > 0) {
      nextNode['firstClearAttemptIndex'] = attemptIndex;
      nextNode['firstClearAt'] = finishedAtMs;
    } else if (prev['firstClearAt'] != null) {
      nextNode['firstClearAt'] = prev['firstClearAt'];
    }
    levels[lvlKey] = nextNode;

    // пересчёт completionPct (ProgressRules.md): floor(sumStars/(N*3)*100) и 100% только при maxStars
    int sumStars = 0;
    for (int i = 1; i <= GameConfig.levelsPerCity; i++) {
      final node = levels['$i'];
      sumStars +=
          (node is Map) ? ((node['bestStars'] as num?)?.toInt() ?? 0) : 0;
    }
    final maxStars = GameConfig.levelsPerCity * GameConfig.maxStarsPerLevel;
    sumStars = sumStars.clamp(0, maxStars);
    final pct = (sumStars == maxStars)
        ? 100
        : ((sumStars / maxStars) * 100.0).floor().clamp(0, 99);

    city['levels'] = levels;
    city['completionPct'] = pct;
    city['lastPlayedAt'] = finishedAtMs;

    cities[cityId] = city;
    obj['cities'] = cities;

    await p.setString(key, jsonEncode(obj));
  }

  void _onTimeout() {
    if (_state != _QState.awaitingAnswer) return;
    _pauseTimer();
    AudioManager.instance.playSfx(Sfx.timeout);

    final q = _currentQuestion();
    final spent = _QuizSessionFactory.timePerQuestionSec * 1000;

    _answersLog.add(
      QuizAnswerLog(
        questionId: q.questionId,
        selectedIndex: null,
        isCorrect: false,
        timeSpentMs: spent,
        timedOut: true,
      ),
    );
    _persistSessionAnswers();

    setState(() => _state = _QState.answeredByTimeout);

    // NEW: авто-переход к следующему вопросу по правилу из дока
    if (_autoNextScheduled) return;
    _autoNextScheduled = true;
    _autoNextTimer?.cancel();
    _autoNextTimer = Timer(const Duration(milliseconds: 450), () async {
      if (!mounted) return;
      if (_state != _QState.answeredByTimeout) return;
      _autoNextScheduled = false;
      await _onNext();
    });
  }

  Future<void> _finish() async {
    // FIX #2: Idempotency — prevent double reward grant
    if (_finished) return;
    _finished = true;

    _pauseTimer();
    _autoNextTimer?.cancel(); // NEW: гасим отложенный auto-next
    _autoNextScheduled = false;

    // FIX: even for duplicate submits user must still see ResultsScreen.
    // We skip re-granting rewards but keep UX flow.
    final sessionId = _session?.sessionId ?? '';
    final isDuplicateFinish = sessionId.isNotEmpty &&
        (await QuizRepository.instance.isSessionFinished(sessionId) ||
            await EventLog.instance.isProcessed(sessionId));

    if (isDuplicateFinish) {
      final correctCount = _answersLog.where((a) => a.isCorrect).length;
      _setAppState(AppState.results);
      final action = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ResultsScreen(
          correctCount: correctCount,
          totalQuestions: _session!.questionCount,
          stars: _starsForCorrect(correctCount),
          rewardXp: 0,
          rewardGold: 0,
          rewardGems: 0,
          rewardEnergyDelta: 0,
          isLastLevel: _args!.levelIndex >= GameConfig.levelsPerCity,
        ),
      );
      if (!mounted) return;
      _setAppState(AppState.idle);
      _safePop(
          {'aborted': true, 'reason': 'duplicate', 'action': action ?? 'home'},
          24);
      return;
    }

    // FIX #1: Transition to results state
    _setAppState(AppState.results);
    AudioManager.instance.playSfx(Sfx.quizFinish);

    final correctCount = _answersLog.where((a) => a.isCorrect).length;
    final finishedAt = DateTime.now().millisecondsSinceEpoch;

    // NEW: total time (скорость) для bestTimeMs и multipliers
    final totalTimeMs = _answersLog.isEmpty
        ? 0
        : _answersLog.fold<int>(0, (a, b) => a + b.timeSpentMs);

    // --- NEW: rewards ---
    final isFinalLevel = _args!.levelIndex == GameConfig.levelsPerCity;
    final baseXp = isFinalLevel ? 200 : 100;
    const baseGold = 50;

    final stars = _starsForCorrect(correctCount);
    final starBonusXp = (stars == 3) ? 20 : (stars == 2 ? 10 : 0);
    final firstClearBonusXp =
        (_args!.attemptIndex == 0) ? (isFinalLevel ? 50 : 25) : 0;
    final baseXpWithBonuses = baseXp + starBonusXp + firstClearBonusXp;

    // save economy/xp into profileSnapshot (LocalOnly)
    final snap = await _readProfileSnapshot();
    final perfM = _performanceMultiplier();
    final roleM = _roleMultiplier(snap);
    final retryM = _retryMultiplier(_args!.attemptIndex);

    // FIX #5: Apply passive bonuses from role skill tree
    final passiveXpM = 1.0 + _passiveBonuses.xpBonusPct;
    final passiveGoldM = 1.0 + _passiveBonuses.goldBonusPct;
    final finalXpBase = max(
        0, (baseXpWithBonuses * perfM * roleM * retryM * passiveXpM).floor());
    final finalGold =
        max(0, (baseGold * perfM * roleM * retryM * passiveGoldM).floor());
    final economy = (snap['economy'] is Map)
        ? Map<String, dynamic>.from(snap['economy'] as Map)
        : <String, dynamic>{};
    final currentGold = (economy['gold'] as num?)?.toInt() ?? 0;

    economy['gold'] = currentGold + finalGold;
    snap['economy'] = economy;

    final dailyBonusXp = _applyDailyXpBonus(snap: snap, stars: stars);
    final finalXp = finalXpBase + dailyBonusXp;

    AchievementsLogic.updateFromQuiz(
      snap: snap,
      correctCount: correctCount,
      totalQuestions: _session!.questionCount,
      stars: stars,
      maxStreak: _maxCorrectStreak(),
    );

    _updateProfileStats(
      snap: snap,
      correctCount: correctCount,
      totalQuestions: _session!.questionCount,
      totalTimeMs: totalTimeMs,
      maxStreak: _maxCorrectStreak(),
    );

    // XP/Level progression (table-based)
    final totalXp = (snap['xp'] as num?)?.toInt() ?? 0;
    final nextXp = totalXp + finalXp;
    snap['xp'] = nextXp;
    final oldLevel = (snap['playerLevel'] as num?)?.toInt() ?? 1;
    final prog = Leveling.computeFromTotalXp(nextXp);
    snap['playerLevel'] = prog.level;
    snap['xpInLevel'] = prog.xpInLevel;
    snap['xpToNext'] = prog.xpToNext;

    // FIX #1: Award skill points on level-up (+1 per level gained)
    if (prog.level > oldLevel) {
      final levelsGained = prog.level - oldLevel;
      final rpMap = _ensureRoleProgress(snap);
      final activeRoleId = rpMap['activeRoleId'] as String;
      final roles = Map<String, dynamic>.from(rpMap['roles'] as Map);
      final activeRole = (roles[activeRoleId] is Map)
          ? Map<String, dynamic>.from(roles[activeRoleId] as Map)
          : <String, dynamic>{};
      final curPts = (activeRole['skillPoints'] as num?)?.toInt() ?? 0;
      final roleLevel = (activeRole['roleLevel'] as num?)?.toInt() ?? 1;
      activeRole['skillPoints'] = curPts + levelsGained;
      activeRole['roleLevel'] = roleLevel < prog.level ? prog.level : roleLevel;
      roles[activeRoleId] = activeRole;
      rpMap['roles'] = roles;
      snap['roleProgress'] = rpMap;
    }

    // rank (MVP): простая шкала, без “pay-to-win”
    snap['rank'] = (prog.level >= 20)
        ? 'Veteran'
        : (prog.level >= 10)
            ? 'Skilled'
            : 'Rookie';

    // FIX #2: Update stars inside profileSnapshot.progress.cities
    // so Home/Profile screens read the same data
    _syncProgressInSnapshot(
      snap: snap,
      countryId: _args!.countryId,
      cityId: _args!.cityId,
      levelIndex: _args!.levelIndex,
      correctCount: correctCount,
      totalTimeMs: totalTimeMs,
      attemptIndex: _args!.attemptIndex,
      finishedAtMs: finishedAt,
    );

    await _writeProfileSnapshot(snap);

    // FIX #7: Record reward in event log for idempotency
    await EventLog.instance.recordQuizReward(
      sessionId: _session!.sessionId,
      xp: finalXp,
      gold: finalGold,
      stars: stars,
    );

    // Also update legacy progress.<countryId> key for LevelScreen compat
    await _updateCountryProgressOnFinish(
      countryId: _args!.countryId,
      cityId: _args!.cityId,
      levelIndex: _args!.levelIndex,
      correctCount: correctCount,
      totalTimeMs: totalTimeMs,
      attemptIndex: _args!.attemptIndex,
      finishedAtMs: finishedAt,
    );

    // NEW: закрываем active session уровня, чтобы следующая попытка собрала новый набор
    await _qbank.clearLevelSession(
        _args!.countryId, _args!.cityId, _args!.levelIndex);

    // FIX #10: Analytics
    AnalyticsService.instance.logQuizFinish(
      sessionId: _session!.sessionId,
      countryId: _args!.countryId,
      cityId: _args!.cityId,
      level: _args!.levelIndex,
      correctCount: correctCount,
      totalQuestions: _session!.questionCount,
      stars: stars,
      xpEarned: finalXp,
      goldEarned: finalGold,
    );

    final result = {
      'submitQuiz': {
        'sessionId': _session!.sessionId,
        'playerId': _args!.playerId,
        'cityId': _session!.cityId,
        'levelIndex': _session!.levelIndex,
        'seed': _session!.seed,
        'questionIds': _session!.questionIds,
        'answersLog': _answersLog.map((e) => e.toJson()).toList(),
        'correctCount': correctCount,
        'finishedAt': finishedAt,

        // NEW: возвращаем награды/множители (удобно для Results экрана)
        'reward': {
          'baseXp': baseXp,
          'starBonusXp': starBonusXp,
          'firstClearBonusXp': firstClearBonusXp,
          'baseXpWithBonuses': baseXpWithBonuses,
          'baseGold': baseGold,
          'finalXpBase': finalXpBase,
          'dailyBonusXp': dailyBonusXp,
          'finalXp': finalXp,
          'finalGold': finalGold,
          'performanceMultiplier': perfM,
          'roleMultiplier': roleM,
          'retryMultiplier': retryM,
        },
      }
    };

    await QuizRepository.instance.finishSession(
      sessionId: _session!.sessionId,
      result: result,
    );

    if (!mounted) return;

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ResultsScreen(
        correctCount: correctCount,
        totalQuestions: _session!.questionCount,
        stars: _starsForCorrect(correctCount),
        rewardXp: finalXp,
        rewardGold: finalGold,
        rewardGems: 0,
        rewardEnergyDelta: 0,
        isLastLevel: _args!.levelIndex >= GameConfig.levelsPerCity,
      ),
    );

    if (!mounted) return;
    _setAppState(AppState
        .idle); // NEW: гарантируем выход из quizActive/results перед навигацией
    _safePop({
      ...result,
      'action': action ?? 'home',
    }, 24);
  }

  void _updateProfileStats({
    required Map<String, dynamic> snap,
    required int correctCount,
    required int totalQuestions,
    required int totalTimeMs,
    required int maxStreak,
  }) {
    final stats = (snap['stats'] is Map)
        ? Map<String, dynamic>.from(snap['stats'] as Map)
        : <String, dynamic>{};
    final totalAnswers = (stats['totalAnswers'] as num?)?.toInt() ?? 0;
    final totalCorrect = (stats['totalCorrect'] as num?)?.toInt() ?? 0;
    final totalAnswerMs = (stats['totalAnswerMs'] as num?)?.toInt() ?? 0;
    final bestStreak = (stats['bestStreak'] as num?)?.toInt() ?? 0;
    final levelsCompleted = (stats['levelsCompleted'] as num?)?.toInt() ?? 0;

    stats['totalAnswers'] = totalAnswers + totalQuestions;
    stats['totalCorrect'] = totalCorrect + correctCount;
    stats['totalAnswerMs'] = totalAnswerMs + totalTimeMs;
    stats['bestStreak'] = max(bestStreak, maxStreak);
    stats['levelsCompleted'] = levelsCompleted + 1;
    snap['stats'] = stats;
  }

  Future<void> _openPause() async {
    if (!mounted || _exiting || _pauseDialogOpen) return;
    _pauseDialogOpen = true;
    _pauseTimer();

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('Пауза'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, 'exit'),
              child: const Text('Выйти')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, 'continue'),
              child: const Text('Продолжить')),
        ],
      ),
    );

    _pauseDialogOpen = false;
    if (!mounted) return;

    if (action == 'exit') {
      _setAppState(AppState.idle); // FIX #1: reset on abort
      await QuizRepository.instance.clearActiveSession();
      AnalyticsService.instance.logQuizAbort(
        countryId: _args!.countryId,
        cityId: _args!.cityId,
        level: _args!.levelIndex,
      );
      _safePop({'aborted': true}, 24);
      return;
    }

    _resumeTimer();
  }

  // FIX #3: Lifecycle observer — pause timer when app goes to background
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (_state == _QState.awaitingAnswer && !_pausedByLifecycle) {
        _pausedByLifecycle = true;
        _pauseTimer();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_pausedByLifecycle) {
        _pausedByLifecycle = false;
        _resumeTimer();
      }
    }
  }

  void _safePop([Object? result, int deferMs = 0]) {
    if (!mounted || _exiting) return;
    setState(() => _exiting = true);
    final delay = Duration(milliseconds: deferMs);
    Future<void>.delayed(delay, () {
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final nav = Navigator.of(context);
        if (nav.canPop()) {
          nav.pop(result);
          return;
        }
        nav.maybePop(result);
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _autoNextTimer?.cancel();
    QuizRepository.instance.clearActiveSession();
    // FIX #1: Reset AppState when leaving quiz
    _setAppState(AppState.idle);
    super.dispose();
  }

  // FIX #1: Helper to set AppState via Riverpod.
  // Uses addPostFrameCallback to avoid modifying provider during build.
  void _setAppState(AppState s) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(appStateProvider.notifier).state = s;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _args ??= QuizScreenArgs.parse(ModalRoute.of(context)?.settings.arguments);

    if (!_initStarted && _session == null && _args != null) {
      _initStarted = true;
      _init();
    }
  }

  Future<void> _init() async {
    // FIX #1 & #3: Set quiz active and register lifecycle observer
    _setAppState(AppState.quizActive);
    WidgetsBinding.instance.addObserver(this);

    // FIX #6: Start quiz BGM
    AudioManager.instance.playBgm(_args!.countryId);

    // FIX #10: Analytics
    AnalyticsService.instance.logQuizStart(
      countryId: _args!.countryId,
      cityId: _args!.cityId,
      level: _args!.levelIndex,
      attemptIndex: _args!.attemptIndex,
    );

    // FIX #5: Load role active skill and passives
    final snap = await _readProfileSnapshot();
    _activeSkill = RoleHelpers.getActiveSkill(snap);
    _passiveBonuses = RoleHelpers.getPassives(snap);
    _roleAbilityUsesRemaining = _activeSkill?.usesPerQuiz ?? 0;

    // Вопросы на уровень (MVP)
    final questions = await _loadQuestionsWithRetry();

    final seed = DateTime.now().millisecondsSinceEpoch;
    final r = Random(seed);

    final answerOrder = <String, List<int>>{};
    for (final q in questions) {
      answerOrder[q.questionId] = _QuizSessionFactory._perm4(r);
    }

    final session = QuizSession(
      sessionId: 'qs_${seed}_${r.nextInt(1 << 20)}',
      cityId: _args!.cityId,
      levelIndex: _args!.levelIndex,
      questionCount: _QuizSessionFactory.questionCount,
      timePerQuestionSec: _QuizSessionFactory.timePerQuestionSec,
      questionIds: questions.map((q) => q.questionId).toList(),
      seed: seed,
      answerOrder: answerOrder,
      startedAtMs: seed,
      state: 'active',
    );

    await QuizRepository.instance.startSession({
      ...session.toJson(),
      'answersLog': <Map<String, dynamic>>[],
      'state': 'active',
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });

    if (!mounted) return;
    setState(() {
      _pool = questions;
      _session = session;
      _idx = 0;
      _helperUsesRemaining = 1;
      _startQuestion();
    });
  }

  Future<List<QuestionDef>> _loadQuestionsWithRetry() async {
    Object? lastError;
    StackTrace? lastStack;
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        final questions = await _qbank.getLevelQuestions(
          args: _args!,
          questionsPerLevel: _QuizSessionFactory.questionCount,
        );
        if (questions.isEmpty) {
          throw StateError('No questions in bank');
        }
        debugPrint(
            'Loaded ${questions.length} questions for ${_args!.countryId}');
        return questions;
      } catch (e, st) {
        lastError = e;
        lastStack = st;
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
      }
    }

    if (lastError != null) {
      debugPrint('Question bank load failed after retry: $lastError');
      debugPrintStack(stackTrace: lastStack);
    }

    return _buildFallbackPoolForCity(_args!.cityId)
        .take(_QuizSessionFactory.questionCount)
        .toList();
  }

  void _startQuestion() {
    _timer?.cancel();
    _autoNextTimer?.cancel();
    _autoNextScheduled = false;

    // FIX #5: Apply passive timer bonus from role skills
    _remainingSec = _QuizSessionFactory.timePerQuestionSec +
        _passiveBonuses.timerBonusSec.floor();
    _state = _QState.awaitingAnswer;
    _selectedDisplayIndex = null;
    _disabledDisplayOptions.clear();
    _shieldActive = false;
    _questionStartedAtMs = DateTime.now().millisecondsSinceEpoch;

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_state != _QState.awaitingAnswer) return;

      setState(() => _remainingSec = max(0, _remainingSec - 1));

      if (_remainingSec <= 0) {
        _onTimeout();
      }
    });
  }

  void _pauseTimer() => _timer?.cancel();

  void _resumeTimer() {
    if (_state != _QState.awaitingAnswer) return;
    _timer?.cancel();

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_state != _QState.awaitingAnswer) return;

      setState(() => _remainingSec = max(0, _remainingSec - 1));

      if (_remainingSec <= 0) {
        _onTimeout();
      }
    });
  }

  QuestionDef _currentQuestion() {
    final qid = _session!.questionIds[_idx];
    return _pool.firstWhere((q) => q.questionId == qid);
  }

  List<int> _orderFor(QuestionDef q) =>
      _session!.answerOrder[q.questionId] ?? const [0, 1, 2, 3];

  int _correctDisplayIndex(QuestionDef q, List<int> order) {
    final correctOrig = q.answers.indexWhere((a) => a.correct);
    for (int d = 0; d < order.length; d++) {
      if (order[d] == correctOrig) return d;
    }
    return 0;
  }

  void _onSelect(int displayIndex) {
    if (_state != _QState.awaitingAnswer) return;
    if (_disabledDisplayOptions.contains(displayIndex)) return;

    final q = _currentQuestion();
    final order = _orderFor(q);
    final origIdx = order[displayIndex];
    var isCorrect = q.answers[origIdx].correct;

    // FIX #5: Shield absorbs one wrong answer
    if (!isCorrect && _shieldActive) {
      _shieldActive = false;
      isCorrect = true; // shield absorbs the mistake
    }

    // FIX #6: SFX on answer
    AudioManager.instance.playSfx(isCorrect ? Sfx.correct : Sfx.wrong);

    _pauseTimer();

    final spent = DateTime.now().millisecondsSinceEpoch - _questionStartedAtMs;
    _answersLog.add(
      QuizAnswerLog(
        questionId: q.questionId,
        selectedIndex: displayIndex,
        isCorrect: isCorrect,
        timeSpentMs:
            spent.clamp(0, _QuizSessionFactory.timePerQuestionSec * 1000),
        timedOut: false,
      ),
    );
    _persistSessionAnswers();

    setState(() {
      _selectedDisplayIndex = displayIndex;
      _state = _QState.answered;
    });
  }

  void _useHelperFiftyFifty() {
    if (_state != _QState.awaitingAnswer) return;
    if (_helperUsesRemaining <= 0) return;

    final q = _currentQuestion();
    final order = _orderFor(q);
    final correctD = _correctDisplayIndex(q, order);

    final candidates = <int>[];
    for (int i = 0; i < 4; i++) {
      if (i == correctD) continue;
      if (_disabledDisplayOptions.contains(i)) continue;
      candidates.add(i);
    }
    if (candidates.isEmpty) return;
    final toDisable =
        candidates.length <= 2 ? candidates : candidates.take(2).toList();

    setState(() {
      _disabledDisplayOptions.addAll(toDisable);
      _helperUsesRemaining = max(0, _helperUsesRemaining - 1);
    });
    AnalyticsService.instance.logHelperUsed(helperType: 'fifty_fifty');
  }

  // FIX #5: Use role-specific active ability
  void _useRoleAbility() {
    if (_state != _QState.awaitingAnswer) return;
    if (_roleAbilityUsesRemaining <= 0) return;
    final skill = _activeSkill;
    if (skill == null) return;

    switch (skill.type) {
      case 'fifty_fifty':
        // Enhanced 50/50: remove up to (1 + power/2) wrong answers
        final q = _currentQuestion();
        final order = _orderFor(q);
        final correctD = _correctDisplayIndex(q, order);
        final candidates = <int>[];
        for (int i = 0; i < 4; i++) {
          if (i == correctD) continue;
          if (_disabledDisplayOptions.contains(i)) continue;
          candidates.add(i);
        }
        if (candidates.isEmpty) return;
        candidates.shuffle();
        final toRemove = min(candidates.length, max(2, 1 + skill.power ~/ 2));
        final toDisable = candidates.take(toRemove).toList();
        setState(() {
          _disabledDisplayOptions.addAll(toDisable);
          _roleAbilityUsesRemaining = max(0, _roleAbilityUsesRemaining - 1);
        });
        break;

      case 'extra_time':
        // Add bonus seconds to current timer
        final bonus = 5 + skill.power * 2;
        setState(() {
          _remainingSec += bonus;
          _roleAbilityUsesRemaining = max(0, _roleAbilityUsesRemaining - 1);
        });
        break;

      case 'shield':
        // Shield: next wrong answer won't count as wrong
        setState(() {
          _shieldActive = true;
          _roleAbilityUsesRemaining = max(0, _roleAbilityUsesRemaining - 1);
        });
        break;

      default:
        // Fallback: generic 50/50
        _useHelperFiftyFifty();
        setState(() {
          _roleAbilityUsesRemaining = max(0, _roleAbilityUsesRemaining - 1);
        });
    }
  }

  Future<void> _onNext() async {
    if (_state == _QState.awaitingAnswer) return;

    if (_idx >= (_session!.questionIds.length - 1)) {
      await _finish();
      return;
    }

    setState(() => _idx += 1);
    _startQuestion();
  }

  void _persistSessionAnswers() {
    final sessionId = _session?.sessionId;
    if (sessionId == null || sessionId.isEmpty) return;
    final answers = _answersLog.map((e) => e.toJson()).toList();
    QuizRepository.instance.persistAnswers(
      sessionId: sessionId,
      answersLog: answers,
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;

    if (_args == null) {
      return const Scaffold(
          body: Center(child: Text('QuizScreenArgs is required')));
    }
    if (session == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final q = _currentQuestion();
    final order = _orderFor(q);
    final correctD = _correctDisplayIndex(q, order);

    final answered = _state != _QState.awaitingAnswer;

    // FIX #4: Show fact after ANY answer (correct, wrong, or timeout)
    final showFact = answered && q.fact.isNotEmpty;

    return PopScope(
      canPop: _exiting,
      onPopInvoked: (didPop) {
        if (didPop || _exiting) return;
        _openPause();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0E0F12),
        body: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/bg/quiz/background_${_args!.countryId}.png',
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
            Positioned.fill(
              child:
                  Container(color: const Color(0xFF0E0F12).withOpacity(0.35)),
            ),
            SafeArea(
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 66, 16, 16),
                    child: Column(
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints.tightFor(
                            height: _questionCardFixedHeight,
                          ),
                          child: _QuestionCard(text: q.prompt),
                        ),
                        const SizedBox(height: 12),
                        _AnswersGrid(
                          answers:
                              List.generate(4, (d) => q.answers[order[d]].text),
                          enabled: !answered,
                          disabled: _disabledDisplayOptions,
                          state: _state,
                          selected: _selectedDisplayIndex,
                          correct: correctD,
                          onTap: _onSelect,
                        ),
                        const SizedBox(height: 12),
                        _HelperBar(
                          enabled: !answered,
                          usesRemaining: _helperUsesRemaining,
                          onTapFiftyFifty: _useHelperFiftyFifty,
                          // FIX #5: Wire role ability
                          roleAbilityLabel: _activeSkill?.name,
                          roleAbilityEnabled:
                              !answered && _roleAbilityUsesRemaining > 0,
                          onTapRoleAbility: _useRoleAbility,
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 40,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: answered
                                ? Align(
                                    key: const ValueKey('report'),
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                              content: Text('Report (TODO)')),
                                        );
                                      },
                                      icon: const Icon(Icons.flag_outlined),
                                      label:
                                          const Text('Пожаловаться на вопрос'),
                                    ),
                                  )
                                : const SizedBox(
                                    key: ValueKey('report_empty'),
                                    width: double.infinity),
                          ),
                        ),
                        SizedBox(
                          height: 96,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: showFact
                                ? _FactBlock(
                                    key: const ValueKey('fact'), text: q.fact)
                                : const SizedBox(
                                    key: ValueKey('fact_empty'),
                                    width: double.infinity),
                          ),
                        ),
                        const Spacer(),
                        SizedBox(
                          height: 52,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            child: answered
                                ? SizedBox(
                                    key: const ValueKey('next'),
                                    width: double.infinity,
                                    child: ElevatedButton(
                                      onPressed: _onNext,
                                      child: Text(
                                          _idx == session.questionCount - 1
                                              ? 'Результаты'
                                              : 'Далее'),
                                    ),
                                  )
                                : const SizedBox(
                                    key: ValueKey('next_empty'),
                                    width: double.infinity),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    top: 10,
                    child: _Hud(
                      remainingSec: _remainingSec,
                      index: _idx + 1,
                      total: session.questionCount,
                      onPause: _openPause,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ResultsScreen extends StatefulWidget {
  final int correctCount;
  final int totalQuestions;
  final int stars;
  final int rewardXp;
  final int rewardGold;
  final int rewardGems;
  final int rewardEnergyDelta;
  final bool isLastLevel;

  const ResultsScreen({
    super.key,
    required this.correctCount,
    required this.totalQuestions,
    required this.stars,
    required this.rewardXp,
    required this.rewardGold,
    required this.rewardGems,
    required this.rewardEnergyDelta,
    required this.isLastLevel,
  });

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen>
    with TickerProviderStateMixin {
  int _visibleStars = 0;
  int _shownGold = 0;
  int _shownXp = 0;
  bool _hudVisible = false;
  int _baseGold = 0;
  int _baseGems = 0;
  int _baseEnergyCur = 0;
  int _baseEnergyMax = 10;
  int _baseTotalXp = 0;
  int _lastAnimatedLevel = 1;
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _goldRowKey = GlobalKey();
  final GlobalKey _xpRowKey = GlobalKey();
  final GlobalKey _goldHudKey = GlobalKey();
  final GlobalKey _xpHudKey = GlobalKey();
  AnimationController? _flightCtrl;
  AnimationController? _levelPulseCtrl;
  List<_RewardFlight> _flights = const <_RewardFlight>[];
  bool _flightStarted = false;
  Timer? _starTimer;
  Timer? _countTimer;

  @override
  void initState() {
    super.initState();
    _loadHudBase();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _hudVisible = true);
    });
    _starTimer = Timer.periodic(const Duration(milliseconds: 120), (t) {
      if (!mounted) return;
      if (_visibleStars >= widget.stars) {
        t.cancel();
        return;
      }
      setState(() => _visibleStars += 1);
    });
    _startCountUp();
    _flightCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..addListener(() {
        if (mounted) setState(() {});
      });
    _levelPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    )..addListener(() {
        if (mounted) setState(() {});
      });

    // Start flights after layout/hud appear.
    Future<void>.delayed(const Duration(milliseconds: 360), _tryStartFlights);
  }

  Future<void> _tryStartFlights() async {
    if (!mounted || _flightStarted) return;
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null) return;

    final goldFrom = _centerGlobal(_goldRowKey);
    final xpFrom = _centerGlobal(_xpRowKey);
    final goldTo = _centerGlobal(_goldHudKey);
    final xpTo = _centerGlobal(_xpHudKey);
    if (goldFrom == null || xpFrom == null || goldTo == null || xpTo == null) {
      // One more frame retry.
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryStartFlights());
      return;
    }

    Offset toLocal(Offset g) => stackBox.globalToLocal(g);

    final flights = <_RewardFlight>[];
    final rnd = Random();
    for (int i = 0; i < 9; i++) {
      final from = toLocal(goldFrom + Offset((rnd.nextDouble() - 0.5) * 18, 0));
      final to = toLocal(goldTo + Offset((rnd.nextDouble() - 0.5) * 12, 0));
      flights.add(_RewardFlight(
        from: from,
        to: to,
        color: const Color(0xFFFFD66B),
        asset: 'assets/ui/icons/gold.png',
        delayMs: i * 45,
        durationMs: 560,
        size: 12 + rnd.nextDouble() * 4,
      ));
    }
    for (int i = 0; i < 6; i++) {
      final from = toLocal(xpFrom + Offset((rnd.nextDouble() - 0.5) * 16, 0));
      final to = toLocal(xpTo + Offset((rnd.nextDouble() - 0.5) * 10, 0));
      flights.add(_RewardFlight(
        from: from,
        to: to,
        color: const Color(0xFF9BD4FF),
        asset: 'assets/fx/xp_orb.png',
        delayMs: 140 + i * 55,
        durationMs: 520,
        size: 10 + rnd.nextDouble() * 3,
      ));
    }

    setState(() {
      _flights = flights;
      _flightStarted = true;
    });
    _flightCtrl?.forward(from: 0);
  }

  Offset? _centerGlobal(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return null;
    return box.localToGlobal(box.size.center(Offset.zero));
  }

  Future<void> _loadHudBase() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(StorageKeys.profileSnapshotJson);
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      final snap = (decoded is Map && decoded['profileSnapshot'] is Map)
          ? Map<String, dynamic>.from(decoded['profileSnapshot'] as Map)
          : (decoded is Map<String, dynamic>)
              ? decoded
              : <String, dynamic>{};
      final economy = (snap['economy'] is Map)
          ? Map<String, dynamic>.from(snap['economy'] as Map)
          : <String, dynamic>{};
      final energy = (snap['energy'] is Map)
          ? Map<String, dynamic>.from(snap['energy'] as Map)
          : <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _baseGold =
            ((economy['gold'] as num?)?.toInt() ?? 0) - widget.rewardGold;
        _baseGems =
            ((economy['gems'] as num?)?.toInt() ?? 0) - widget.rewardGems;
        _baseEnergyCur = ((energy['current'] as num?)?.toInt() ?? 0) -
            widget.rewardEnergyDelta;
        _baseEnergyMax = (energy['max'] as num?)?.toInt() ?? 10;
        _baseTotalXp = (snap['xp'] as num?)?.toInt() ?? 0;
        _lastAnimatedLevel = Leveling.computeFromTotalXp(_baseTotalXp).level;
      });
    } catch (_) {}
  }

  void _startCountUp() {
    const totalMs = 650;
    const stepMs = 16;
    int elapsed = 0;
    _countTimer = Timer.periodic(const Duration(milliseconds: stepMs), (t) {
      elapsed += stepMs;
      final p = (elapsed / totalMs).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(p);
      if (!mounted) return;
      setState(() {
        _shownGold = (widget.rewardGold * eased).round();
        _shownXp = (widget.rewardXp * eased).round();
      });
      final currentLevel =
          Leveling.computeFromTotalXp(_baseTotalXp + _shownXp).level;
      if (currentLevel > _lastAnimatedLevel) {
        _lastAnimatedLevel = currentLevel;
        _levelPulseCtrl?.forward(from: 0);
      }
      if (elapsed >= totalMs) {
        t.cancel();
        setState(() {
          _shownGold = widget.rewardGold;
          _shownXp = widget.rewardXp;
        });
        final finalLevel =
            Leveling.computeFromTotalXp(_baseTotalXp + _shownXp).level;
        if (finalLevel > _lastAnimatedLevel) {
          _lastAnimatedLevel = finalLevel;
          _levelPulseCtrl?.forward(from: 0);
        }
      }
    });
  }

  @override
  void dispose() {
    _starTimer?.cancel();
    _countTimer?.cancel();
    _flightCtrl?.dispose();
    _levelPulseCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lp = Leveling.computeFromTotalXp(_baseTotalXp + _shownXp);
    final hudProgress =
        lp.xpToNext > 0 ? (lp.xpInLevel / lp.xpToNext).clamp(0.0, 1.0) : 1.0;
    final pulseT = _levelPulseCtrl?.value ?? 0.0;
    final pulse = 1.0 + 0.08 * (1 - (2 * pulseT - 1).abs());
    final glow = (1.0 - (2 * pulseT - 1).abs()).clamp(0.0, 1.0);

    return WillPopScope(
      onWillPop: () async => false,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          key: _stackKey,
          children: [
            Positioned(
              left: 16,
              right: 16,
              top: 12,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                offset: _hudVisible ? Offset.zero : const Offset(0, -0.5),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 240),
                  opacity: _hudVisible ? 1 : 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF111522),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0x22FFFFFF)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            _TopHudValue(
                              iconAsset: 'assets/ui/icons/diamond.png',
                              value: (_baseGems + widget.rewardGems).toString(),
                              iconColor: const Color(0xFFB9A6FF),
                            ),
                            const SizedBox(width: 6),
                            _TopHudValue(
                              key: _goldHudKey,
                              iconAsset: 'assets/ui/icons/gold.png',
                              value: (_baseGold + _shownGold).toString(),
                              iconColor: const Color(0xFFFFD66B),
                            ),
                            const SizedBox(width: 6),
                            _TopHudValue(
                              iconAsset: 'assets/ui/icons/energy.png',
                              value:
                                  '${(_baseEnergyCur + widget.rewardEnergyDelta).clamp(0, _baseEnergyMax)}/$_baseEnergyMax',
                              iconColor: const Color(0xFF7FFFD4),
                            ),
                            const Spacer(),
                            const _TopHudValue(
                              icon: Icons.settings,
                              value: '',
                              iconColor: Colors.white70,
                              compact: true,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Transform.scale(
                          scale: pulse,
                          child: Container(
                            key: _xpHudKey,
                            height: 26,
                            width: double.infinity,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xE6FFFFFF),
                              borderRadius: BorderRadius.circular(14),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF9BD4FF)
                                      .withValues(alpha: 0.35 * glow),
                                  blurRadius: 14 + 12 * glow,
                                  spreadRadius: 0.4 + 0.6 * glow,
                                ),
                              ],
                            ),
                            child: Text(
                              'Lv ${lp.level} • ${lp.xpInLevel}/${lp.xpToNext} XP',
                              style: const TextStyle(
                                color: Color(0xFF1B1E2B),
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: LinearProgressIndicator(
                            value: hudProgress,
                            minHeight: 7,
                            backgroundColor: Colors.white12,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFF9BD4FF),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Center(
              child: Dialog(
                backgroundColor: const Color(0xFF1B1E2B),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                insetPadding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Результаты',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Правильных ответов: ${widget.correctCount} из ${widget.totalQuestions}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _RewardRow(
                        key: _goldRowKey,
                        iconAsset: 'assets/ui/icons/gold.png',
                        label: 'Gold',
                        value: '+$_shownGold',
                        valueColor: const Color(0xFFFFD66B),
                      ),
                      const SizedBox(height: 8),
                      _RewardRow(
                        key: _xpRowKey,
                        iconAsset: 'assets/fx/xp_orb.png',
                        label: 'XP',
                        value: '+$_shownXp',
                        valueColor: const Color(0xFF9BD4FF),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(3, (i) {
                          final filled = i < _visibleStars;
                          return AnimatedOpacity(
                            duration: const Duration(milliseconds: 180),
                            opacity: filled ? 1 : 0.25,
                            child: Icon(
                              filled ? Icons.star : Icons.star_border,
                              color: const Color(0xFFFFD66B),
                              size: 28,
                            ),
                          );
                        }),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () =>
                                  Navigator.of(context).pop('home'),
                              child: const Text('Домой'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () =>
                                  Navigator.of(context).pop('retry'),
                              child: const Text('Заново'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () => Navigator.of(context).pop('next'),
                          child: const Text('Далее'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_flightStarted && _flightCtrl != null)
              ..._buildFlightWidgets(_flightCtrl!.value),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildFlightWidgets(double t) {
    const totalMs = 1300.0;
    final elapsedMs = t * totalMs;
    return _flights.map((f) {
      final localT = ((elapsedMs - f.delayMs) / f.durationMs).clamp(0.0, 1.0);
      if (localT <= 0 || localT >= 1) return const SizedBox.shrink();
      final eased = Curves.easeOutCubic.transform(localT);
      final pos = _quadBezier(f.from, f.control, f.to, eased);
      final opacity = (1.0 - localT * 0.9).clamp(0.0, 1.0);
      final scale = lerpDouble(1.0, 0.76, localT) ?? 1.0;
      return Positioned(
        left: pos.dx - f.size / 2,
        top: pos.dy - f.size / 2,
        child: Opacity(
          opacity: opacity,
          child: Transform.scale(
            scale: scale,
            child: Image.asset(
              f.asset,
              width: f.size,
              height: f.size,
              errorBuilder: (_, __, ___) => Container(
                width: f.size,
                height: f.size,
                decoration:
                    BoxDecoration(color: f.color, shape: BoxShape.circle),
              ),
            ),
          ),
        ),
      );
    }).toList();
  }

  Offset _quadBezier(Offset p0, Offset p1, Offset p2, double t) {
    final u = 1 - t;
    final x = (u * u * p0.dx) + (2 * u * t * p1.dx) + (t * t * p2.dx);
    final y = (u * u * p0.dy) + (2 * u * t * p1.dy) + (t * t * p2.dy);
    return Offset(x, y);
  }
}

class _RewardRow extends StatelessWidget {
  final String iconAsset;
  final String label;
  final String value;
  final Color valueColor;

  const _RewardRow({
    super.key,
    required this.iconAsset,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF161A2A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Row(
        children: [
          Image.asset(
            iconAsset,
            width: 18,
            height: 18,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.circle, color: Colors.white70, size: 16),
          ),
          const SizedBox(width: 8),
          Text(label,
              style: const TextStyle(
                  color: Colors.white70, fontWeight: FontWeight.w800)),
          const Spacer(),
          Text(value,
              style: TextStyle(color: valueColor, fontWeight: FontWeight.w900)),
        ],
      ),
    );
  }
}

class _TopHudValue extends StatelessWidget {
  final String? iconAsset;
  final IconData? icon;
  final String value;
  final Color iconColor;
  final bool compact;

  const _TopHudValue({
    super.key,
    this.iconAsset,
    this.icon,
    required this.value,
    required this.iconColor,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minWidth: compact ? 36 : 74),
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10, vertical: compact ? 7 : 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1320),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (iconAsset != null)
            Image.asset(
              iconAsset!,
              width: compact ? 14 : 16,
              height: compact ? 14 : 16,
              errorBuilder: (_, __, ___) =>
                  Icon(Icons.circle, color: iconColor, size: 12),
            )
          else if (icon != null)
            Icon(icon, color: iconColor, size: compact ? 14 : 16),
          if (value.isNotEmpty) ...[
            const SizedBox(width: 6),
            Text(
              value,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

class _RewardFlight {
  final Offset from;
  final Offset to;
  final Color color;
  final String asset;
  final int delayMs;
  final int durationMs;
  final double size;

  const _RewardFlight({
    required this.from,
    required this.to,
    required this.color,
    required this.asset,
    required this.delayMs,
    required this.durationMs,
    required this.size,
  });

  Offset get control => Offset((from.dx + to.dx) / 2, min(from.dy, to.dy) - 84);
}

// FIX: эти виджеты должны существовать как top-level class'ы (иначе build их не найдёт)

class _Hud extends StatelessWidget {
  final int remainingSec;
  final int index;
  final int total;
  final VoidCallback onPause;

  const _Hud({
    required this.remainingSec,
    required this.index,
    required this.total,
    required this.onPause,
  });

  @override
  Widget build(BuildContext context) {
    final t = remainingSec.clamp(0, 99).toString().padLeft(2, '0');
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF151822),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0x22FFFFFF)),
          ),
          child: Text('$t s',
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w900)),
        ),
        const Spacer(),
        Text('Вопрос $index / $total',
            style: const TextStyle(
                color: Colors.white70, fontWeight: FontWeight.w800)),
        const Spacer(),
        IconButton(
          onPressed: onPause,
          icon: const Icon(Icons.pause_circle_outline),
          color: Colors.white70,
        ),
      ],
    );
  }
}

class _QuestionCard extends StatelessWidget {
  final String text;
  const _QuestionCard({required this.text});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return ConstrainedBox(
          constraints: BoxConstraints.tightFor(height: constraints.maxHeight),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xF2FFFFFF),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0x22FFFFFF)),
              boxShadow: const [
                BoxShadow(
                    blurRadius: 18,
                    offset: Offset(0, 10),
                    color: Color(0x22000000)),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Scrollbar(
                  thumbVisibility: false,
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: Text(
                      text,
                      textScaler: TextScaler.noScaling,
                      style: const TextStyle(
                          color: Color(0xFF1C1F2A),
                          fontWeight: FontWeight.w800,
                          fontSize: 16),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AnswersGrid extends StatelessWidget {
  final List<String> answers; // display order
  final bool enabled;
  final Set<int> disabled;
  final _QState state;
  final int? selected;
  final int correct;
  final void Function(int displayIndex) onTap;

  const _AnswersGrid({
    required this.answers,
    required this.enabled,
    required this.disabled,
    required this.state,
    required this.selected,
    required this.correct,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    Color bgFor(int i) {
      if (state == _QState.awaitingAnswer) return const Color(0xF2FFFFFF);
      if (state == _QState.answeredByTimeout) return const Color(0xFFE9ECF5);

      if (i == correct) return const Color(0xFFDCF2E3);
      if (selected == i && selected != correct) return const Color(0xFFF2D6D9);
      return const Color(0xFFE9ECF5);
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 4,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 2.1,
      ),
      itemBuilder: (_, i) {
        final isDisabled = disabled.contains(i);
        return InkWell(
          onTap: (enabled && !isDisabled) ? () => onTap(i) : null,
          borderRadius: BorderRadius.circular(18),
          child: Opacity(
            opacity: isDisabled ? 0.35 : 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: bgFor(i),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0x22000000)),
                boxShadow: const [
                  BoxShadow(
                      blurRadius: 12,
                      offset: Offset(0, 6),
                      color: Color(0x14000000)),
                ],
              ),
              child: Center(
                child: Text(
                  answers[i],
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: Color(0xFF1C1F2A), fontWeight: FontWeight.w800),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HelperBar extends StatelessWidget {
  final bool enabled;
  final int usesRemaining;
  final VoidCallback onTapFiftyFifty;
  // FIX #5: Role ability button
  final String? roleAbilityLabel;
  final bool roleAbilityEnabled;
  final VoidCallback? onTapRoleAbility;

  const _HelperBar({
    required this.enabled,
    required this.usesRemaining,
    required this.onTapFiftyFifty,
    this.roleAbilityLabel,
    this.roleAbilityEnabled = false,
    this.onTapRoleAbility,
  });

  @override
  Widget build(BuildContext context) {
    final canUse = enabled && usesRemaining > 0;
    return Row(
      children: [
        Expanded(
          child: _HelperButton(
            label: '50/50',
            enabled: canUse,
            onTap: onTapFiftyFifty,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _HelperButton(
            label: roleAbilityLabel ?? 'Способность',
            enabled: roleAbilityEnabled,
            onTap: onTapRoleAbility ?? () {},
          ),
        ),
      ],
    );
  }
}

class _HelperButton extends StatelessWidget {
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  const _HelperButton({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xF2FFFFFF),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0x22000000)),
            boxShadow: const [
              BoxShadow(
                  blurRadius: 10,
                  offset: Offset(0, 5),
                  color: Color(0x14000000)),
            ],
          ),
          child: Text(
            label,
            style: const TextStyle(
                color: Color(0xFF1C1F2A), fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }
}

class _FactBlock extends StatelessWidget {
  final String text;
  const _FactBlock({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxHeight: 120),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xF2FFFFFF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x22000000)),
        boxShadow: const [
          BoxShadow(
              blurRadius: 12, offset: Offset(0, 6), color: Color(0x14000000)),
        ],
      ),
      child: SingleChildScrollView(
        child: Text(text,
            style: const TextStyle(
                color: Color(0xFF1C1F2A), fontWeight: FontWeight.w700)),
      ),
    );
  }
}
