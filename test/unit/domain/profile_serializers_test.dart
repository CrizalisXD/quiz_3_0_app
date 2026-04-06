import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/domain/models/energy_state.dart';
import 'package:quiz_3_0_app/core/domain/serializers/profile_serializers.dart';

void main() {
  test('ProfileSerializers round-trip keeps key fields', () {
    final raw = <String, dynamic>{
      'schemaVersion': 1,
      'character': {'id': 'char_1'},
      'economy': {'gold': 123, 'gems': 4},
      'energy': {
        'current': 7,
        'max': 10,
        'regenRateSec': 1200,
        'lastUpdateAt': 42,
      },
      'progress': {'cities': {}},
      'roleProgress': {},
      'achievements': {},
    };
    final model = ProfileSerializers.fromMap(raw);
    expect(model.schemaVersion, 1);
    expect(model.energy is EnergyState, true);
    final back = ProfileSerializers.toMap(model);
    expect(back['economy']['gold'], 123);
    expect(back['energy']['current'], 7);
    expect(back['schemaVersion'], 1);
  });
}

