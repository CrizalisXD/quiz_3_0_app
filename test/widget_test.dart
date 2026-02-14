// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/screens/login_screen.dart';

void main() {
  testWidgets('Login screen renders', (WidgetTester tester) async {
    // Stub SharedPreferences so LocalAuthStore doesn't crash
    SharedPreferences.setMockInitialValues({});

    // Bypass the FutureBuilder/asset validation by directly rendering LoginScreen
    // wrapped in MaterialApp (QuizApp's FutureBuilder loads assets unavailable in tests)
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: LoginScreen(),
        ),
      ),
    );

    // First pump renders the widget tree
    await tester.pump();

    // Second pump lets postFrameCallback in didChangeDependencies fire
    await tester.pump(const Duration(milliseconds: 100));

    // Third pump lets setState from autoLoginCheck / idle transition render
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Вход'), findsOneWidget);
  });
}
