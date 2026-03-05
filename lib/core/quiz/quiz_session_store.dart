import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class QuizSessionStore {
  QuizSessionStore._();
  static final QuizSessionStore instance = QuizSessionStore._();

  static const String _activeSessionKey = 'quiz_session.active';
  static const String _sessionsIndexKey = 'quiz_session.index';

  Future<SharedPreferences> get _prefs async => SharedPreferences.getInstance();

  Future<void> saveActiveSession(Map<String, dynamic> sessionJson) async {
    final prefs = await _prefs;
    final encoded = jsonEncode(sessionJson);
    await prefs.setString(_activeSessionKey, encoded);

    final sessionId = sessionJson['sessionId'] as String?;
    if (sessionId != null && sessionId.isNotEmpty) {
      await prefs.setString(_sessionKey(sessionId), encoded);
      final idx = prefs.getStringList(_sessionsIndexKey) ?? const <String>[];
      if (!idx.contains(sessionId)) {
        final next = [...idx, sessionId];
        await prefs.setStringList(_sessionsIndexKey, _trimIndex(next));
      }
    }
  }

  Future<Map<String, dynamic>?> readActiveSession() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_activeSessionKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<void> saveAnswersLog({
    required String sessionId,
    required List<Map<String, dynamic>> answersLog,
  }) async {
    final session = await readSessionById(sessionId);
    if (session == null) return;
    session['answersLog'] = answersLog;
    session['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
    await saveActiveSession(session);
  }

  Future<void> markFinished({
    required String sessionId,
    required Map<String, dynamic> result,
  }) async {
    final session = await readSessionById(sessionId) ?? <String, dynamic>{'sessionId': sessionId};
    session['state'] = 'finished';
    session['finishedAt'] = DateTime.now().millisecondsSinceEpoch;
    session['result'] = result;
    await _saveById(sessionId, session);

    final active = await readActiveSession();
    if (active != null && active['sessionId'] == sessionId) {
      final prefs = await _prefs;
      await prefs.remove(_activeSessionKey);
    }
  }

  Future<bool> isFinished(String sessionId) async {
    final session = await readSessionById(sessionId);
    if (session == null) return false;
    return session['state'] == 'finished';
  }

  Future<Map<String, dynamic>?> readSessionById(String sessionId) async {
    final prefs = await _prefs;
    final raw = prefs.getString(_sessionKey(sessionId));
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<void> clearActiveSession() async {
    final prefs = await _prefs;
    await prefs.remove(_activeSessionKey);
  }

  Future<void> _saveById(String sessionId, Map<String, dynamic> sessionJson) async {
    final prefs = await _prefs;
    await prefs.setString(_sessionKey(sessionId), jsonEncode(sessionJson));

    final idx = prefs.getStringList(_sessionsIndexKey) ?? const <String>[];
    if (!idx.contains(sessionId)) {
      final next = [...idx, sessionId];
      await prefs.setStringList(_sessionsIndexKey, _trimIndex(next));
    }
  }

  String _sessionKey(String sessionId) => 'quiz_session.$sessionId';

  List<String> _trimIndex(List<String> ids) {
    const keep = 200;
    if (ids.length <= keep) return ids;
    return ids.sublist(ids.length - keep);
  }
}
