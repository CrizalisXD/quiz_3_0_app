import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/material.dart';

import 'core/content_validator.dart';
import 'core/iap/iap_manager.dart';
import 'screens/login_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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

  // FIX: Remove ProviderScope wrapper here — it's now inside QuizApp._buildApp()
  runApp(const QuizApp());
}
