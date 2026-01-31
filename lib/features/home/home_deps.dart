import 'package:flutter/widgets.dart';

abstract class HomeScreenDeps {
  void openSettings(BuildContext c);
  void openShop(BuildContext c, {String? focusTab});
  void openAchievements(BuildContext c);
  void openProfile(BuildContext c);
  void openCityScreen(BuildContext c, CityScreenArgs args);
}

class CityScreenArgs {
  final String cityId;
  const CityScreenArgs({required this.cityId});
}

class HomeDepsProvider extends InheritedWidget {
  final HomeScreenDeps deps;

  const HomeDepsProvider({
    super.key,
    required this.deps,
    required super.child,
  });

  static HomeScreenDeps of(BuildContext context) {
    final w = context.dependOnInheritedWidgetOfExactType<HomeDepsProvider>();
    assert(w != null, 'HomeDepsProvider не найден в дереве виджетов');
    return w!.deps;
  }

  @override
  bool updateShouldNotify(HomeDepsProvider oldWidget) => deps != oldWidget.deps;
}
