import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class LocalTransactionService {
  LocalTransactionService._();
  static final LocalTransactionService instance = LocalTransactionService._();

  static const String _ledgerKey = 'local_tx.ledger';
  static const int _maxEvents = 1000;

  Future<SharedPreferences> get _prefs async => SharedPreferences.getInstance();

  Future<LocalTxResult<T>> run<T>({
    required String eventId,
    required String type,
    required String sourceKey,
    required Future<T> Function() apply,
    Map<String, dynamic>? payload,
  }) async {
    final ledger = await _readLedger();

    final byEventId = ledger.where((e) => e.eventId == eventId).toList();
    if (byEventId.isNotEmpty) {
      final existing = byEventId.first;
      return LocalTxResult<T>.duplicate(existing);
    }

    final byTypeSource = ledger.where((e) => e.type == type && e.sourceKey == sourceKey && e.applied).toList();
    if (byTypeSource.isNotEmpty) {
      return LocalTxResult<T>.duplicate(byTypeSource.first);
    }

    final pending = LocalTxEntry(
      eventId: eventId,
      type: type,
      sourceKey: sourceKey,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      applied: false,
      payload: payload,
    );

    ledger.add(pending);
    await _writeLedger(ledger);

    try {
      final value = await apply();
      final idx = ledger.indexWhere((e) => e.eventId == eventId);
      if (idx >= 0) {
        ledger[idx] = ledger[idx].copyWith(applied: true, appliedAt: DateTime.now().millisecondsSinceEpoch);
      }
      await _writeLedger(ledger);
      return LocalTxResult<T>.applied(value);
    } catch (e) {
      final idx = ledger.indexWhere((ev) => ev.eventId == eventId);
      if (idx >= 0) {
        ledger.removeAt(idx);
      }
      await _writeLedger(ledger);
      rethrow;
    }
  }

  Future<bool> isApplied({
    required String type,
    required String sourceKey,
  }) async {
    final ledger = await _readLedger();
    return ledger.any((e) => e.type == type && e.sourceKey == sourceKey && e.applied);
  }

  Future<List<LocalTxEntry>> _readLedger() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_ledgerKey);
    if (raw == null || raw.trim().isEmpty) return <LocalTxEntry>[];

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <LocalTxEntry>[];
      return decoded
          .whereType<Map>()
          .map((m) => LocalTxEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return <LocalTxEntry>[];
    }
  }

  Future<void> _writeLedger(List<LocalTxEntry> entries) async {
    final prefs = await _prefs;
    final trimmed = entries.length > _maxEvents ? entries.sublist(entries.length - _maxEvents) : entries;
    await prefs.setString(_ledgerKey, jsonEncode(trimmed.map((e) => e.toJson()).toList()));
  }
}

class LocalTxResult<T> {
  final bool applied;
  final bool duplicate;
  final LocalTxEntry? existing;
  final T? value;

  const LocalTxResult._({
    required this.applied,
    required this.duplicate,
    this.existing,
    this.value,
  });

  factory LocalTxResult.applied(T value) => LocalTxResult._(
        applied: true,
        duplicate: false,
        value: value,
      );

  factory LocalTxResult.duplicate(LocalTxEntry existing) => LocalTxResult._(
        applied: false,
        duplicate: true,
        existing: existing,
      );
}

class LocalTxEntry {
  final String eventId;
  final String type;
  final String sourceKey;
  final int createdAt;
  final bool applied;
  final int? appliedAt;
  final Map<String, dynamic>? payload;

  const LocalTxEntry({
    required this.eventId,
    required this.type,
    required this.sourceKey,
    required this.createdAt,
    required this.applied,
    this.appliedAt,
    this.payload,
  });

  LocalTxEntry copyWith({
    bool? applied,
    int? appliedAt,
  }) {
    return LocalTxEntry(
      eventId: eventId,
      type: type,
      sourceKey: sourceKey,
      createdAt: createdAt,
      applied: applied ?? this.applied,
      appliedAt: appliedAt ?? this.appliedAt,
      payload: payload,
    );
  }

  factory LocalTxEntry.fromJson(Map<String, dynamic> j) {
    return LocalTxEntry(
      eventId: (j['eventId'] as String?) ?? '',
      type: (j['type'] as String?) ?? '',
      sourceKey: (j['sourceKey'] as String?) ?? '',
      createdAt: (j['createdAt'] as num?)?.toInt() ?? 0,
      applied: j['applied'] == true,
      appliedAt: (j['appliedAt'] as num?)?.toInt(),
      payload: j['payload'] is Map ? Map<String, dynamic>.from(j['payload'] as Map) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'eventId': eventId,
        'type': type,
        'sourceKey': sourceKey,
        'createdAt': createdAt,
        'applied': applied,
        'appliedAt': appliedAt,
        'payload': payload,
      };
}
