import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/achievements.dart';

void main() {
  test('claim is idempotent and rewards are granted once', () {
    final snap = <String, dynamic>{
      'economy': {'gold': 100, 'gems': 0},
      'energy': {'current': 1, 'max': 10},
      'achievements': {
        'answers_25': {
          'currentValue': 25,
          'status': 'completed',
          'claimedAt': null,
        },
      },
    };

    final first = AchievementsLogic.claim(
      snap: snap,
      achievementId: 'answers_25',
    );
    final second = AchievementsLogic.claim(
      snap: snap,
      achievementId: 'answers_25',
    );

    expect(first, isTrue);
    expect(second, isFalse);

    final economy = Map<String, dynamic>.from(snap['economy'] as Map);
    expect(economy['gold'], 350); // +250 only once

    final progress = AchievementsLogic.load(snap);
    expect(progress['answers_25']?.status, 'claimed');
    expect(progress['answers_25']?.claimedAt, isNotNull);
  });
}
