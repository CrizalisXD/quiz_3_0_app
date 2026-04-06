import 'package:flutter_test/flutter_test.dart';
import 'package:quiz_3_0_app/core/navigation/nav_routes.dart';

import 'package:quiz_3_0_app/features/achievements/achievements_screen.dart' as ach;
import 'package:quiz_3_0_app/features/roles/role_skill_tree_screen.dart' as roles;
import 'package:quiz_3_0_app/features/quiz/quiz_screen.dart' as quiz;
import 'package:quiz_3_0_app/features/settings/settings_screen.dart' as settings;
import 'package:quiz_3_0_app/features/city/city_screen.dart' as city;
import 'package:quiz_3_0_app/features/shop/shop_screen.dart' as shop;
import 'package:quiz_3_0_app/features/levels/level_screen.dart' as levels;

void main() {
  group('NavRoutes consistency', () {
    test('screen.routeName equals NavRoutes.*', () {
      expect(ach.AchievementsScreen.routeName, NavRoutes.achievements);
      expect(roles.RoleSkillTreeScreen.routeName, NavRoutes.roleSkillTree);
      expect(quiz.QuizScreen.routeName, NavRoutes.quiz);
      expect(settings.SettingsScreen.routeName, NavRoutes.settings);
      expect(city.CityScreen.routeName, NavRoutes.city);
      expect(shop.ShopScreen.routeName, NavRoutes.shop);
      expect(levels.LevelScreen.routeName, NavRoutes.levels);
    });
  });
}

