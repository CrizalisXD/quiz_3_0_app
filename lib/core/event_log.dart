// Event log for idempotency.
// Tracks processed quiz session IDs and other events locally.
// When the backend is wired, this log can be synced to prevent replay attacks.

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class EventLog {
  EventLog._();
  static final EventLog instance = EventLog._();

  static const _storageKey = 'kumo_event_log';
  static const _maxEntries = 500; // ring buffer

  List<EventEntry>? _cache;

  /// Load log from SharedPreferences.
  Future<List<EventEntry>> _load() async {
    if (_cache != null) return _cache!;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) {
      _cache = [];
      return _cache!;
    }
    try {
      final list = jsonDecode(raw) as List;
      _cache = list.map((e) => EventEntry.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      _cache = [];
    }
    return _cache!;
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    final list = _cache ?? [];
    await prefs.setString(_storageKey, jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  /// Check if a session ID has already been processed.
  Future<bool> isProcessed(String sessionId) async {
    final log = await _load();
    return log.any((e) => e.sessionId == sessionId && e.type == EventType.quizRewardGranted);
  }

  /// Record that a quiz session reward has been granted.
  Future<void> recordQuizReward({
    required String sessionId,
    required int xp,
    required int gold,
    required int stars,
  }) async {
    final log = await _load();
    log.add(EventEntry(
      type: EventType.quizRewardGranted,
      sessionId: sessionId,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      data: {'xp': xp, 'gold': gold, 'stars': stars},
    ));

    // Trim to ring buffer size
    while (log.length > _maxEntries) {
      log.removeAt(0);
    }
    _cache = log;
    await _save();
  }

  /// Record a generic event.
  Future<void> record({
    required EventType type,
    String? sessionId,
    Map<String, dynamic>? data,
  }) async {
    final log = await _load();
    log.add(EventEntry(
      type: type,
      sessionId: sessionId,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      data: data,
    ));
    while (log.length > _maxEntries) {
      log.removeAt(0);
    }
    _cache = log;
    await _save();
  }

  /// Get all event entries (for debugging/export).
  Future<List<EventEntry>> getAll() => _load();
}

enum EventType {
  quizRewardGranted,
  quizStarted,
  quizAborted,
  levelUp,
  purchase,
  achievementClaimed,
}

class EventEntry {
  final EventType type;
  final String? sessionId;
  final int timestamp;
  final Map<String, dynamic>? data;

  EventEntry({
    required this.type,
    this.sessionId,
    required this.timestamp,
    this.data,
  });

  factory EventEntry.fromJson(Map<String, dynamic> j) {
    return EventEntry(
      type: EventType.values.firstWhere(
        (e) => e.name == j['type'],
        orElse: () => EventType.quizRewardGranted,
      ),
      sessionId: j['sessionId'] as String?,
      timestamp: (j['timestamp'] as num?)?.toInt() ?? 0,
      data: j['data'] is Map ? Map<String, dynamic>.from(j['data'] as Map) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type.name,
        if (sessionId != null) 'sessionId': sessionId,
        'timestamp': timestamp,
        if (data != null) 'data': data,
      };
}
