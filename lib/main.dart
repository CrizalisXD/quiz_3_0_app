import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/content_validator.dart';
import 'core/iap/iap_manager.dart';
import 'core/migrations/local_profile_migrations.dart';
import 'core/quiz/quiz_session_store.dart';
import 'features/settings/settings_screen.dart';
import 'screens/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalProfileMigrations.run();
  // Local-Only crash policy: unfinished quiz session is lost on relaunch.
  await QuizSessionStore.instance.clearActiveSession();
  await bootstrapAppSettings();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught platform error: $error');
    return true;
  };

  // Initialise IAP in background (non-blocking)
  IapManager.instance.init();

  // FIX #11: Content validation at startup (non-blocking, debug-only warnings)
  ContentValidator.validate();

  // Keep a single root ProviderScope for the whole app lifecycle.
  runApp(const ProviderScope(child: QuizApp()));
}
