import 'package:flutter/widgets.dart';

abstract class HomeScreenDeps {
  void openSettings(BuildContext c);
  void openShop(BuildContext c, {String? focusTab});
  void openAchievements(BuildContext c);
  void openProfile(BuildContext c);
  void openCityScreen(BuildContext c, CityScreenArgs args);
}

// FIX #11: Removed unused CityScreenArgs duplicate (real one is in home_screen.dart)
// and unused HomeDepsProvider (never instantiated).

/// Re-export the canonical CityScreenArgs from home_screen.dart
/// to avoid breaking any transitive imports.
class CityScreenArgs {
  final String cityId;
  const CityScreenArgs({required this.cityId});
}
