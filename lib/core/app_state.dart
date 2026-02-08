import 'package:flutter_riverpod/flutter_riverpod.dart';

/// AppStateRules.md
enum AppState { idle, quizActive, results }

final appStateProvider = StateProvider<AppState>((ref) => AppState.idle);
