import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/leveling.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
class QuizScreen extends StatefulWidget {
  static const routeName = '/quiz';

  const QuizScreen({super.key});

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

/// ------------------------------------------------------------
/// Data contracts (MVP)
/// ------------------------------------------------------------
enum QuizMode { normal, retry }

class QuizScreenArgs {
  final String countryId; // NEW
  final String cityId;
  final int levelIndex; // 1..10
  final int attemptIndex; // plays ДО инкремента
  final QuizMode mode;
  final String playerId; // serverUserId|guestLocalId|local

  const QuizScreenArgs({
    required this.countryId,
    required this.cityId,
    required this.levelIndex,
    required this.attemptIndex,
    required this.mode,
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
      final modeStr = (m['mode'] as String?) ?? 'normal';
      if (countryId == null || cityId == null || levelIndex == null) return null;
      return QuizScreenArgs(
        countryId: countryId,
        cityId: cityId,
        levelIndex: levelIndex,
        attemptIndex: attemptIndex,
        mode: modeStr == 'retry' ? QuizMode.retry : QuizMode.normal,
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
  final Map<String, List<int>> answerOrder; // questionId -> [origIdx,...] length=4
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
  static String usedCountry(String countryId) => 'localStorage.qbank.used.$countryId';
  static String activeSession(String countryId, String cityId, int level) => 'localStorage.qsession.active.$countryId.$cityId.$level';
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
          .map((a) => AnswerDef(text: (a['text'] as String?) ?? '', correct: a['correct'] == true))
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
        issuedIds: (j['issuedIds'] as List? ?? const []).map((e) => e.toString()).toList(),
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
    final raw = await rootBundle.loadString('assets/content/question_bank/$countryId.json');
    final decoded = jsonDecode(raw);
    final obj = decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
    final arr = (obj['questions'] as List? ?? const []);
    return arr.map((e) => _BankQuestion.fromJson(Map<String, dynamic>.from(e as Map))).where((q) {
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
    final list = p.getStringList(_QBankKeys.usedCountry(countryId)) ?? const <String>[];
    return list.toSet();
  }

  Future<void> _writeUsedSet(String countryId, Set<String> used) async {
    final p = await _prefs;
    await p.setStringList(_QBankKeys.usedCountry(countryId), used.toList());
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

  Future<void> _saveSession(String countryId, String cityId, int level, _QSession session) async {
    final p = await _prefs;
    await p.setString(_QBankKeys.activeSession(countryId, cityId, level), jsonEncode(session.toJson()));
  }

  Future<void> clearLevelSession(String countryId, String cityId, int level) async {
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

    final seed = _stableHash32('${args.playerId}:${args.countryId}:${args.cityId}:${args.levelIndex}:${args.attemptIndex}');
    final session = await _getOrCreateSession(
      countryId: args.countryId,
      cityId: args.cityId,
      level: args.levelIndex,
      seed: seed,
    );

    // рестарт уровня -> тот же набор
    if (session.issuedIds.isNotEmpty) {
      final byId = {for (final q in bank) q.id: q};
      return session.issuedIds.map((id) => byId[id]).whereType<_BankQuestion>().take(questionsPerLevel).map((q) => q.toQuestionDef()).toList();
    }

    // no_repeat_until_exhausted
    List<_BankQuestion> fresh = bank.where((q) => !used.contains(q.id)).toList();
    if (fresh.length < questionsPerLevel) {
      used = <String>{};
      await _writeUsedSet(args.countryId, used);
      fresh = bank;
    }

    final picked = _pickDeterministic(fresh, seed, questionsPerLevel);
    session.issuedIds.addAll(picked.map((q) => q.id));
    await _saveSession(args.countryId, args.cityId, args.levelIndex, session);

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
  static const int questionCount = 10;
  static const int timePerQuestionSec = 20;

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

class _QuizScreenState extends State<QuizScreen> {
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

  // NEW: авто-переход после timeout, чтобы не дергать несколько раз
  bool _autoNextScheduled = false;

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
        'energy': {'current': 10, 'max': 10, 'regenRateSec': 1200, 'lastUpdateAt': now},
        'progress': {'cities': {}},
        'roleProgress': {},
        'achievements': {},
      };
      await p.setString(StorageKeys.profileSnapshotJson, jsonEncode({'profileSnapshot': snap}));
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
    await p.setString(StorageKeys.profileSnapshotJson, jsonEncode({'profileSnapshot': snap}));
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
    final accuracy = (correct / 10.0).clamp(0.0, 1.0);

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
        : _answersLog.map((e) => e.timeSpentMs).fold<int>(0, (a, b) => a + b) / _answersLog.length;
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
    final streakBonus = ((streak / 10.0) * 0.1).clamp(0.0, 0.1);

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
    if (activeRoleId == null || roles.isEmpty || roles[activeRoleId] is! Map) return 1.0;
    final activeRole = Map<String, dynamic>.from(roles[activeRoleId] as Map);
    final roleLevel = (activeRole['roleLevel'] as num?)?.toInt() ?? 0;

    if (roleLevel >= 10) return 1.2;
    if (roleLevel >= 5) return 1.15;
    if (roleLevel > 0) return 1.1;
    return 1.0;
  }

  int _starsForCorrect(int correct) {
    if (correct == 10) return 3;
    if (correct >= 8) return 2;
    if (correct >= 5) return 1;
    return 0;
  }

  int _applyDailyXpBonus({
    required Map<String, dynamic> snap,
    required int stars,
  }) {
    final today = _todayKey();
    final daily = (snap['daily'] is Map) ? Map<String, dynamic>.from(snap['daily'] as Map) : <String, dynamic>{};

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

    progress['levelsCompleted'] = (progress['levelsCompleted'] as num? ?? 0).toInt() + 1;
    progress['starsEarned'] = (progress['starsEarned'] as num? ?? 0).toInt() + stars;
    if (stars == 3) {
      progress['levelsWith3Stars'] = (progress['levelsWith3Stars'] as num? ?? 0).toInt() + 1;
    }

    int bonus = 0;
    if (!(claimed['daily1'] == true) && (progress['levelsCompleted'] as num? ?? 0) >= 3) {
      bonus += 150;
      claimed['daily1'] = true;
    }
    if (!(claimed['daily2'] == true) && (progress['starsEarned'] as num? ?? 0) >= 6) {
      bonus += 200;
      claimed['daily2'] = true;
    }
    if (!(claimed['daily3'] == true) && (progress['levelsWith3Stars'] as num? ?? 0) >= 1) {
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

  Future<void> _updateCountryProgressOnFinish({
    required String countryId,
    required String cityId,
    required int levelIndex,
    required int correctCount,
    required int totalTimeMs,
  }) async {
    final p = await SharedPreferences.getInstance();
    final key = 'progress.$countryId';
    final raw = p.getString(key);

    Map<String, dynamic> obj;
    try {
      obj = (raw == null || raw.trim().isEmpty) ? <String, dynamic>{} : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      obj = <String, dynamic>{};
    }

    obj['cities'] ??= <String, dynamic>{};
    final cities = (obj['cities'] is Map) ? Map<String, dynamic>.from(obj['cities'] as Map) : <String, dynamic>{};

    final city = (cities[cityId] is Map) ? Map<String, dynamic>.from(cities[cityId] as Map) : <String, dynamic>{};
    city['isUnlocked'] ??= (cityId == 'city_1'); // минимальный fallback
    city['levels'] ??= <String, dynamic>{};

    final levels = (city['levels'] is Map) ? Map<String, dynamic>.from(city['levels'] as Map) : <String, dynamic>{};
    final lvlKey = levelIndex.toString();
    final prev = (levels[lvlKey] is Map) ? Map<String, dynamic>.from(levels[lvlKey] as Map) : <String, dynamic>{};

    final prevBestCorrect = (prev['bestCorrect'] as num?)?.toInt() ?? 0;
    final prevBestStars = (prev['bestStars'] as num?)?.toInt() ?? 0;
    final prevBestTime = (prev['bestTimeMs'] as num?)?.toInt();

    final nextBestCorrect = max(prevBestCorrect, correctCount);
    final nextBestStars = max(prevBestStars, _starsForCorrect(correctCount));

    // время: меньше = лучше
    final nextBestTime = (prevBestTime == null) ? totalTimeMs : min(prevBestTime, totalTimeMs);

    levels[lvlKey] = {
      'bestStars': nextBestStars,
      'bestCorrect': nextBestCorrect,
      'bestTimeMs': nextBestTime,
      // plays уже инкрементируется в LevelScreen (мы не трогаем)
      'plays': (prev['plays'] as num?)?.toInt() ?? 0,
    };

    // пересчёт completionPct (ProgressRules.md): floor(sumStars/(5*3)*100) и 100% только при maxStars
    int sumStars = 0;
    for (int i = 1; i <= 5; i++) {
      final node = levels['$i'];
      sumStars += (node is Map) ? ((node['bestStars'] as num?)?.toInt() ?? 0) : 0;
    }
    sumStars = sumStars.clamp(0, 15);
    final pct = (sumStars == 15) ? 100 : ((sumStars / 15.0) * 100.0).floor().clamp(0, 99);

    city['levels'] = levels;
    city['completionPct'] = pct;

    cities[cityId] = city;
    obj['cities'] = cities;

    await p.setString(key, jsonEncode(obj));
  }

  void _onTimeout() {
    if (_state != _QState.awaitingAnswer) return;
    _pauseTimer();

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
    _pauseTimer();

    final correctCount = _answersLog.where((a) => a.isCorrect).length;
    final finishedAt = DateTime.now().millisecondsSinceEpoch;

    // NEW: total time (скорость) для bestTimeMs и multipliers
    final totalTimeMs = _answersLog.isEmpty ? 0 : _answersLog.fold<int>(0, (a, b) => a + b.timeSpentMs);

    // --- NEW: rewards ---
    final isFinalLevel = _args!.levelIndex == 5;
    final baseXp = isFinalLevel ? 200 : 100;
    const baseGold = 50;

    final stars = _starsForCorrect(correctCount);
    final starBonusXp = (stars == 3) ? 20 : (stars == 2 ? 10 : 0);
    final firstClearBonusXp = (_args!.attemptIndex == 0) ? (isFinalLevel ? 50 : 25) : 0;
    final baseXpWithBonuses = baseXp + starBonusXp + firstClearBonusXp;

    // save economy/xp into profileSnapshot (LocalOnly)
    final snap = await _readProfileSnapshot();
    final perfM = _performanceMultiplier();
    final roleM = _roleMultiplier(snap);
    final retryM = _retryMultiplier(_args!.attemptIndex);

    final finalXpBase = max(0, (baseXpWithBonuses * perfM * roleM * retryM).floor());
    final finalGold = max(0, (baseGold * perfM * roleM * retryM).floor());
    final economy = (snap['economy'] is Map) ? Map<String, dynamic>.from(snap['economy'] as Map) : <String, dynamic>{};
    final currentGold = (economy['gold'] as num?)?.toInt() ?? 0;

    economy['gold'] = currentGold + finalGold;
    snap['economy'] = economy;

    final dailyBonusXp = _applyDailyXpBonus(snap: snap, stars: stars);
    final finalXp = finalXpBase + dailyBonusXp;

    // XP/Level progression (table-based)
    final totalXp = (snap['xp'] as num?)?.toInt() ?? 0;
    final nextXp = totalXp + finalXp;
    snap['xp'] = nextXp;
    final prog = Leveling.computeFromTotalXp(nextXp);
    snap['playerLevel'] = prog.level;
    snap['xpInLevel'] = prog.xpInLevel;
    snap['xpToNext'] = prog.xpToNext;

    // rank (MVP): простая шкала, без “pay-to-win”
    snap['rank'] = (prog.level >= 20)
        ? 'Veteran'
        : (prog.level >= 10)
            ? 'Skilled'
            : 'Rookie';

    await _writeProfileSnapshot(snap);

    // NEW: update progress.<countryId> (bestStars/bestCorrect/bestTimeMs)
    await _updateCountryProgressOnFinish(
      countryId: _args!.countryId,
      cityId: _args!.cityId,
      levelIndex: _args!.levelIndex,
      correctCount: correctCount,
      totalTimeMs: totalTimeMs,
    );

    // NEW: закрываем active session уровня, чтобы следующая попытка собрала новый набор
    await _qbank.clearLevelSession(_args!.countryId, _args!.cityId, _args!.levelIndex);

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

    if (!mounted) return;
    Navigator.of(context).pop(result);
  }

  Future<void> _openPause() async {
    _pauseTimer();

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('Пауза'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 'exit'), child: const Text('Выйти')),
          ElevatedButton(onPressed: () => Navigator.pop(context, 'continue'), child: const Text('Продолжить')),
        ],
      ),
    );

    if (!mounted) return;

    if (action == 'exit') {
      Navigator.of(context).pop({'aborted': true});
      return;
    }

    _resumeTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _autoNextTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _args ??= QuizScreenArgs.parse(ModalRoute.of(context)?.settings.arguments);

    if (_session == null && _args != null) {
      _init();
    }
  }

  Future<void> _init() async {
    // 10 вопросов на уровень (MVP)
    final questions = await _loadQuestionsWithRetry();

    final seed = DateTime.now().millisecondsSinceEpoch;
    final r = Random(seed);

    final answerOrder = <String, List<int>>{};
    for (final q in questions) {
      answerOrder[q.questionId] = _QuizSessionFactory._perm4(r);
    }

    if (!mounted) return;
    setState(() {
      _pool = questions;
      _session = QuizSession(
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
        debugPrint('Loaded ${questions.length} questions for ${_args!.countryId}');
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

    _remainingSec = _QuizSessionFactory.timePerQuestionSec;
    _state = _QState.awaitingAnswer;
    _selectedDisplayIndex = null;
    _disabledDisplayOptions.clear();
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

  List<int> _orderFor(QuestionDef q) => _session!.answerOrder[q.questionId] ?? const [0, 1, 2, 3];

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
    final isCorrect = q.answers[origIdx].correct;

    _pauseTimer();

    final spent = DateTime.now().millisecondsSinceEpoch - _questionStartedAtMs;
    _answersLog.add(
      QuizAnswerLog(
        questionId: q.questionId,
        selectedIndex: displayIndex,
        isCorrect: isCorrect,
        timeSpentMs: spent.clamp(0, _QuizSessionFactory.timePerQuestionSec * 1000),
        timedOut: false,
      ),
    );

    setState(() {
      _selectedDisplayIndex = displayIndex;
      _state = _QState.answered;
    });
  }

  void _useHelperRemoveOneWrong() {
    if (_state != _QState.awaitingAnswer) return;
    if (_helperUsesRemaining <= 0) return;

    final q = _currentQuestion();
    final order = _orderFor(q);
    final correctD = _correctDisplayIndex(q, order);

    int? candidate;
    for (int i = 0; i < 4; i++) {
      if (i == correctD) continue;
      if (_disabledDisplayOptions.contains(i)) continue;
      candidate = i;
      break;
    }
    if (candidate == null) return;

    setState(() {
      _disabledDisplayOptions.add(candidate!);
      _helperUsesRemaining = max(0, _helperUsesRemaining - 1);
    });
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

  @override
  Widget build(BuildContext context) {
    final session = _session;

    if (_args == null) {
      return const Scaffold(body: Center(child: Text('QuizScreenArgs is required')));
    }
    if (session == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final q = _currentQuestion();
    final order = _orderFor(q);
    final correctD = _correctDisplayIndex(q, order);

    final answered = _state != _QState.awaitingAnswer;
    final timedOut = _state == _QState.answeredByTimeout;

    // факт: только после ответа и только если ответ правильный
    final showFact = answered && !timedOut && (_answersLog.isNotEmpty && _answersLog.last.isCorrect);

    return PopScope(
      canPop: false,
      onPopInvoked: (_) => _openPause(),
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
              child: Container(color: const Color(0xFF0E0F12).withOpacity(0.35)),
            ),
            SafeArea(
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 66, 16, 16),
                    child: Column(
                      children: [
                    _QuestionCard(text: q.prompt),
                    const SizedBox(height: 12),
                    _AnswersGrid(
                      answers: List.generate(4, (d) => q.answers[order[d]].text),
                      enabled: !answered,
                      disabled: _disabledDisplayOptions,
                      state: _state,
                      selected: _selectedDisplayIndex,
                      correct: correctD,
                      onTap: _onSelect,
                    ),
                    const SizedBox(height: 12),

                    _HelperStub(
                      enabled: !answered,
                      usesRemaining: _helperUsesRemaining,
                      onTap: _useHelperRemoveOneWrong,
                    ),
                    const SizedBox(height: 8),

                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: answered
                          ? Align(
                              key: const ValueKey('report'),
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Report (TODO)')),
                                  );
                                },
                                icon: const Icon(Icons.flag_outlined),
                                label: const Text('Пожаловаться на вопрос'),
                              ),
                            )
                          : const SizedBox.shrink(key: ValueKey('report_empty')),
                    ),

                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: showFact
                          ? _FactBlock(key: const ValueKey('fact'), text: q.fact)
                          : const SizedBox.shrink(key: ValueKey('fact_empty')),
                    ),

                    const Spacer(),

                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: answered
                          ? SizedBox(
                              key: const ValueKey('next'),
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: _onNext,
                                child: Text(_idx == session.questionCount - 1 ? 'Результат' : 'Далее'),
                              ),
                            )
                          : const SizedBox.shrink(key: ValueKey('next_empty')),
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
          child: Text('$t s', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
        ),
        const Spacer(),
        Text('Вопрос $index / $total', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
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
    return Container(
      height: 170,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xF2FFFFFF),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x22FFFFFF)),
        boxShadow: const [
          BoxShadow(blurRadius: 18, offset: Offset(0, 10), color: Color(0x22000000)),
        ],
      ),
      child: SingleChildScrollView(
        child: Text(
          text,
          style: const TextStyle(color: Color(0xFF1C1F2A), fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ),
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
                  BoxShadow(blurRadius: 12, offset: Offset(0, 6), color: Color(0x14000000)),
                ],
              ),
              child: Center(
                child: Text(
                  answers[i],
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF1C1F2A), fontWeight: FontWeight.w800),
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

class _HelperStub extends StatelessWidget {
  final bool enabled;
  final int usesRemaining;
  final VoidCallback onTap;

  const _HelperStub({
    required this.enabled,
    required this.usesRemaining,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final canUse = enabled && usesRemaining > 0;
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: InkWell(
        onTap: canUse ? onTap : null,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xF2FFFFFF),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0x22000000)),
            boxShadow: const [
              BoxShadow(blurRadius: 12, offset: Offset(0, 6), color: Color(0x14000000)),
            ],
          ),
          child: Text(
            'Helper: убрать 1 неверный ответ ($usesRemaining)',
            style: const TextStyle(color: Color(0xFF1C1F2A), fontWeight: FontWeight.w800),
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
          BoxShadow(blurRadius: 12, offset: Offset(0, 6), color: Color(0x14000000)),
        ],
      ),
      child: SingleChildScrollView(
        child: Text(text, style: const TextStyle(color: Color(0xFF1C1F2A), fontWeight: FontWeight.w700)),
      ),
    );
  }
}
