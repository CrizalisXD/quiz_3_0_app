import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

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
/// Local-only store for anti-repeat retry window
/// ------------------------------------------------------------
class _QuizLocalStore {
  static String _kLastSession(String playerId, String cityId, int levelIndex) =>
      'quiz.lastSession.$playerId.$cityId.$levelIndex';

  final SharedPreferences prefs;
  _QuizLocalStore(this.prefs);

  List<String> loadLastQuestionIdsOrEmpty(String playerId, String cityId, int levelIndex) {
    final raw = prefs.getString(_kLastSession(playerId, cityId, levelIndex));
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.map((e) => e.toString()).toList();
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveLastQuestionIds(String playerId, String cityId, int levelIndex, List<String> ids) async {
    await prefs.setString(_kLastSession(playerId, cityId, levelIndex), jsonEncode(ids));
  }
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

  static String _newSessionId(int seed) => 'qs_${seed}_${Random(seed).nextInt(1 << 20)}';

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

  static QuizSession start({
    required QuizScreenArgs args,
    required List<QuestionDef> pool,
    required List<String> retryBlockedIds,
    required int seed,
  }) {
    final r = Random(seed);

    // 1) базовый пул
    final allIds = pool.map((q) => q.questionId).toList();

    // 2) retry: исключаем последние 10 по возможности
    final blocked = retryBlockedIds.toSet();
    final allowed = args.mode == QuizMode.retry ? allIds.where((id) => !blocked.contains(id)).toList() : allIds;

    // 3) pick 10 уникальных, fallback для маленького пула
    final picked = <String>[];

    void pickFrom(List<String> source) {
      final s = List<String>.from(source);
      // shuffle deterministic
      for (int i = s.length - 1; i > 0; i--) {
        final j = r.nextInt(i + 1);
        final tmp = s[i];
        s[i] = s[j];
        s[j] = tmp;
      }
      for (final id in s) {
        if (picked.length >= questionCount) break;
        if (picked.contains(id)) continue;
        picked.add(id);
      }
    }

    pickFrom(allowed);

    if (picked.length < questionCount) {
      // fallback: добираем из полного пула (разрешая повторы относительно lastSession),
      // но стараемся минимум 5 новых (если возможно).
      final minNewCount = 5;
      final newCount = picked.where((id) => !blocked.contains(id)).length;
      if (args.mode == QuizMode.retry && newCount < minNewCount) {
        // сначала максимально добрать новых (если есть)
        final remainingNew = allowed.where((id) => !picked.contains(id)).toList();
        pickFrom(remainingNew);
      }
      // затем добираем чем есть
      pickFrom(allIds);
    }

    // если совсем мало вопросов — срежем до доступного
    final finalPicked = picked.take(questionCount).toList();

    // 4) answerOrder per question (перемешивание один раз на сессию)
    final answerOrder = <String, List<int>>{};
    for (final qid in finalPicked) {
      answerOrder[qid] = _perm4(r);
    }

    return QuizSession(
      sessionId: _newSessionId(seed),
      cityId: args.cityId,
      levelIndex: args.levelIndex,
      questionCount: questionCount,
      timePerQuestionSec: timePerQuestionSec,
      questionIds: finalPicked,
      seed: seed,
      answerOrder: answerOrder,
      startedAtMs: seed,
      state: 'active',
    );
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

  _QState _state = _QState.awaitingAnswer;
  int? _selectedDisplayIndex; // 0..3
  int _questionStartedAtMs = 0;
  final List<QuizAnswerLog> _answersLog = [];

  // NEW: авто-переход после timeout, чтобы не дергать несколько раз
  bool _autoNextScheduled = false;

  // --- NEW: reward + persistence helpers (LocalOnly MVP) ---
  Future<Map<String, dynamic>> _readProfileSnapshot() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('localStorage.profileSnapshot');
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
      await p.setString('localStorage.profileSnapshot', jsonEncode({'profileSnapshot': snap}));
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
    await p.setString('localStorage.profileSnapshot', jsonEncode({'profileSnapshot': snap}));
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
    // MVP-аппроксимация из дока:
    // учитываем % правильных + серии + скорость
    final correct = _answersLog.where((a) => a.isCorrect).length;
    final accuracy = (_answersLog.isEmpty) ? 0.0 : (correct / _answersLog.length).clamp(0.0, 1.0);

    final streak = _maxCorrectStreak();
    final streakScore = (_answersLog.isEmpty) ? 0.0 : (streak / _answersLog.length).clamp(0.0, 1.0);

    final avgMs = _answersLog.isEmpty
        ? (_QuizSessionFactory.timePerQuestionSec * 1000).toDouble()
        : _answersLog.map((e) => e.timeSpentMs).fold<int>(0, (a, b) => a + b) / _answersLog.length;

    final speedScore = (1.0 - (avgMs / (_QuizSessionFactory.timePerQuestionSec * 1000))).clamp(0.0, 1.0);

    // базовый множитель: 0.8..1.8 (чтобы награды не прыгали слишком сильно)
    final m = 0.8 + (0.8 * accuracy) + (0.15 * streakScore) + (0.25 * speedScore);
    return m.clamp(0.6, 2.0);
  }

  double _roleMultiplier() {
    // MVP: пока без влияния role-skill-tree на награду, но точка расширения здесь.
    return 1.0;
  }

  int _starsForCorrect(int correct) {
    if (correct >= 10) return 3;
    if (correct >= 8) return 2;
    if (correct >= 6) return 1;
    return 0;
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

    // пересчёт completionPct (ProgressRules.md): floor(sumStars/(10*3)*100) и 100% только при maxStars
    int sumStars = 0;
    for (int i = 1; i <= 10; i++) {
      final node = levels['$i'];
      sumStars += (node is Map) ? ((node['bestStars'] as num?)?.toInt() ?? 0) : 0;
    }
    sumStars = sumStars.clamp(0, 30);
    final pct = (sumStars == 30) ? 100 : ((sumStars / 30.0) * 100.0).floor().clamp(0, 99);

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
    Future<void>.delayed(const Duration(milliseconds: 450), () async {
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
    const baseXp = 100;
    const baseGold = 500;

    final perfM = _performanceMultiplier();
    final roleM = _roleMultiplier();
    final retryM = _retryMultiplier(_args!.attemptIndex);

    final finalXp = max(0, (baseXp * perfM * roleM * retryM).round());
    final finalGold = max(0, (baseGold * perfM * roleM * retryM).round());

    // save economy/xp into profileSnapshot (LocalOnly)
    final snap = await _readProfileSnapshot();
    final economy = (snap['economy'] is Map) ? Map<String, dynamic>.from(snap['economy'] as Map) : <String, dynamic>{};
    final currentGold = (economy['gold'] as num?)?.toInt() ?? 0;

    economy['gold'] = currentGold + finalGold;
    snap['economy'] = economy;

    // MVP XP: храним totalXp на корне + уровень как floor(xp/1000)+1
    final totalXp = (snap['xp'] as num?)?.toInt() ?? 0;
    final nextXp = totalXp + finalXp;
    snap['xp'] = nextXp;

    final nextPlayerLevel = (nextXp ~/ 1000) + 1;
    snap['playerLevel'] = nextPlayerLevel;

    // rank (MVP): простая шкала, без “pay-to-win”
    snap['rank'] = (nextPlayerLevel >= 20)
        ? 'Veteran'
        : (nextPlayerLevel >= 10)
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
          'baseGold': baseGold,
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
    List<QuestionDef> questions;
    try {
      questions = await _qbank.getLevelQuestions(
        args: _args!,
        questionsPerLevel: _QuizSessionFactory.questionCount,
      );
      if (questions.length < _QuizSessionFactory.questionCount) {
        throw StateError('Not enough questions in bank');
      }
    } catch (_) {
      questions = _buildFallbackPoolForCity(_args!.cityId)
          .take(_QuizSessionFactory.questionCount)
          .toList();
    }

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
      _startQuestion();
    });
  }

  void _startQuestion() {
    _timer?.cancel();
    _autoNextScheduled = false;

    _remainingSec = _QuizSessionFactory.timePerQuestionSec;
    _state = _QState.awaitingAnswer;
    _selectedDisplayIndex = null;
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
        body: SafeArea(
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
                      state: _state,
                      selected: _selectedDisplayIndex,
                      correct: correctD,
                      onTap: _onSelect,
                    ),
                    const SizedBox(height: 12),

                    _HelperStub(enabled: !answered),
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
        color: const Color(0xFF151822),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: SingleChildScrollView(
        child: Text(
          text,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
        ),
      ),
    );
  }
}

class _AnswersGrid extends StatelessWidget {
  final List<String> answers; // display order
  final bool enabled;
  final _QState state;
  final int? selected;
  final int correct;
  final void Function(int displayIndex) onTap;

  const _AnswersGrid({
    required this.answers,
    required this.enabled,
    required this.state,
    required this.selected,
    required this.correct,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    Color bgFor(int i) {
      if (state == _QState.awaitingAnswer) return const Color(0xFF151822);
      if (state == _QState.answeredByTimeout) return const Color(0xFF1B1E2B);

      if (i == correct) return const Color(0xFF1E6B3A);
      if (selected == i && selected != correct) return const Color(0xFF7A2430);
      return const Color(0xFF1B1E2B);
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
        return InkWell(
          onTap: enabled ? () => onTap(i) : null,
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: bgFor(i),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0x22FFFFFF)),
            ),
            child: Center(
              child: Text(
                answers[i],
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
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
  const _HelperStub({required this.enabled});

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF151822),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0x22FFFFFF)),
        ),
        child: const Text(
          'Role Helper (TODO)',
          style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w800),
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
        color: const Color(0xFF151822),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: SingleChildScrollView(
        child: Text(text, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
      ),
    );
  }
}
