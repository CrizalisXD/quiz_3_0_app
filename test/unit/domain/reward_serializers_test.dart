import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/domain/serializers/reward_serializers.dart';

void main() {
  test('RewardSerializers round-trip', () {
    final e = RewardSerializers.fromMap({
      'kind': 'level_completed',
      'payload': {'levelId': 'city_1:level_3', 'gold': 50},
    });
    final m = RewardSerializers.toMap(e);
    expect(m['kind'], 'level_completed');
    expect(m['payload']['gold'], 50);
  });
}

