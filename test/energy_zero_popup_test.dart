import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/features/levels/level_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Level start is blocked and shows energy zero popup', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      StorageKeys.profileSnapshotJson: jsonEncode({
        'profileSnapshot': {
          'energy': {
            'current': 0,
            'max': 10,
            'regenRateSec': 1200,
            'lastUpdateAt': DateTime.now().millisecondsSinceEpoch,
          },
        },
      }),
      'progress.japan': jsonEncode({
        'cities': {
          'city_1': {
            'isUnlocked': true,
            'levels': {
              for (int i = 1; i <= 10; i++)
                '$i': {
                  'bestStars': 0,
                  'bestCorrect': 0,
                  'bestTimeMs': null,
                  'plays': 0,
                },
            },
            'completionPct': 0,
          },
        },
      }),
    });

    const args = LevelScreenArgs(
      countryId: 'japan',
      countryName: 'Japan',
      cityId: 'city_1',
      cityName: 'City 1',
    );

    await tester.pumpWidget(
      MaterialApp(
        onGenerateRoute: (settings) {
          return MaterialPageRoute(
            settings: const RouteSettings(name: '/levels', arguments: args),
            builder: (_) => const LevelScreen(),
          );
        },
      ),
    );

    await tester.pumpAndSettle();
    await tester.tap(find.text('Уровень 1'));
    // Avoid pumpAndSettle here: the dialog starts a periodic timer.
    await tester.pump();
    for (int i = 0;
        i < 20 && find.text('Нет энергии').evaluate().isEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Нет энергии'), findsOneWidget);
    expect(find.text('Подождать'), findsOneWidget);
    expect(find.text('В магазин'), findsOneWidget);
  });
}
