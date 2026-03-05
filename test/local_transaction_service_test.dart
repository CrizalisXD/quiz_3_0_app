import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/transactions/local_transaction_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('deduplicates by eventId', () async {
    SharedPreferences.setMockInitialValues({});
    final tx = LocalTransactionService.instance;
    var appliedCount = 0;

    final r1 = await tx.run<bool>(
      eventId: 'evt-1',
      type: 'reward',
      sourceKey: 'session-1',
      apply: () async {
        appliedCount += 1;
        return true;
      },
    );

    final r2 = await tx.run<bool>(
      eventId: 'evt-1',
      type: 'reward',
      sourceKey: 'session-1',
      apply: () async {
        appliedCount += 1;
        return true;
      },
    );

    expect(r1.applied, isTrue);
    expect(r2.duplicate, isTrue);
    expect(appliedCount, 1);
  });

  test('deduplicates by type+sourceKey for applied events', () async {
    SharedPreferences.setMockInitialValues({});
    final tx = LocalTransactionService.instance;
    var appliedCount = 0;

    final r1 = await tx.run<bool>(
      eventId: 'evt-1',
      type: 'achievement_claim',
      sourceKey: 'answers_25',
      apply: () async {
        appliedCount += 1;
        return true;
      },
    );

    final r2 = await tx.run<bool>(
      eventId: 'evt-2',
      type: 'achievement_claim',
      sourceKey: 'answers_25',
      apply: () async {
        appliedCount += 1;
        return true;
      },
    );

    expect(r1.applied, isTrue);
    expect(r2.duplicate, isTrue);
    expect(appliedCount, 1);
  });
}
