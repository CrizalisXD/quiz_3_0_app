import 'package:flutter/material.dart';

import 'package:quiz_3_0_app/core/app_state.dart';

class NavigationGuard {
  NavigationGuard._();

  static const Set<String> _serviceRoutes = {
    '/settings',
    '/profile',
    '/shop',
    '/achievements',
    '/role-skill-tree',
  };

  static const Set<String> _resultsExitRoutes = {
    '',
    '/home',
    '/levels',
    '/city',
  };

  static bool canOpenRoute(AppState state, String? routeName) {
    final route = routeName ?? '';

    switch (state) {
      case AppState.idle:
        return true;
      case AppState.quizActive:
        // Strict quiz isolation: only quiz-related route allowed.
        return route == '/quiz';
      case AppState.results:
        // During results only exit actions are allowed, and all service routes blocked.
        if (_serviceRoutes.contains(route)) return false;
        return _resultsExitRoutes.contains(route);
    }
  }

  static bool canOpenServiceOverlay(AppState state) {
    return state == AppState.idle;
  }
}

class GuardBlockedScreen extends StatelessWidget {
  const GuardBlockedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    });
    return const Scaffold(body: SizedBox.shrink());
  }
}
