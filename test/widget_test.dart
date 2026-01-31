// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:quiz_3_0_app/screens/login_screen.dart';

void main() {
  testWidgets('Login screen renders', (WidgetTester tester) async {
    await tester.pumpWidget(const QuizApp());

    // FIX: дать кадр(ы) на postFrameCallback + возможные microtasks
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Вход'), findsOneWidget);
  });
}
