import 'package:quiz_3_0_app/core/domain/models/reward_event.dart';

class RewardSerializers {
  static RewardEvent fromMap(Map<String, dynamic> map) =>
      RewardEvent(kind: (map['kind'] as String?) ?? 'unknown', payload: (map['payload'] is Map) ? Map<String, dynamic>.from(map['payload'] as Map) : <String, dynamic>{});

  static Map<String, dynamic> toMap(RewardEvent e) => <String, dynamic>{
        'kind': e.kind,
        'payload': e.payload,
      };
}

