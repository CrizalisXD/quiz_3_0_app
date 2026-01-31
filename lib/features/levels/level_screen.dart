// NOTE: этот файл был повреждён (дубли/обрывы/классы внутри методов).
// Быстрый FIX: заменить файл на минимально рабочий LevelScreen, чтобы проект снова компилировался.

import 'package:flutter/material.dart';
import 'package:quiz_3_0_app/features/quiz/quiz_screen.dart';

class LevelScreenArgs {
  final String countryId;
  final String countryName;
  final String cityId; // city_1..city_5
  final String cityName; // "City 1"
  final String? cityArtAsset;

  const LevelScreenArgs({
    required this.countryId,
    required this.countryName,
    required this.cityId,
    required this.cityName,
    this.cityArtAsset,
  });

  static LevelScreenArgs? parse(Object? raw) {
    if (raw is LevelScreenArgs) return raw;
    if (raw is Map) {
      final m = raw.cast<String, dynamic>();
      final countryId = m['countryId'] as String?;
      final countryName = m['countryName'] as String?;
      final cityId = m['cityId'] as String?;
      final cityName = m['cityName'] as String?;
      if (countryId == null || countryName == null || cityId == null || cityName == null) return null;
      return LevelScreenArgs(
        countryId: countryId,
        countryName: countryName,
        cityId: cityId,
        cityName: cityName,
        cityArtAsset: m['cityArtAsset'] as String?,
      );
    }
    return null;
  }
}

class LevelScreen extends StatefulWidget {
  static const routeName = '/levels';
  const LevelScreen({super.key});

  @override
  State<LevelScreen> createState() => _LevelScreenState();
}

class _LevelScreenState extends State<LevelScreen> {
  LevelScreenArgs? _args;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _args ??= LevelScreenArgs.parse(ModalRoute.of(context)?.settings.arguments);
  }

  Future<void> _startLevel(int levelIndex) async {
    final a = _args;
    if (a == null) return;

    final quizArgs = {
      'countryId': a.countryId,
      'cityId': a.cityId,
      'levelIndex': levelIndex,
      'attemptIndex': 0,
      'playerId': 'local',
      'mode': 'normal',
    };

    await Navigator.of(context).pushNamed(QuizScreen.routeName, arguments: quizArgs);
  }

  @override
  Widget build(BuildContext context) {
    final a = _args;
    if (a == null) {
      return const Scaffold(body: Center(child: Text('LevelScreenArgs is required')));
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0E0F12),
        foregroundColor: Colors.white,
        title: Text(a.cityName),
      ),
      body: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        itemCount: 10,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final levelIndex = i + 1;
          return ListTile(
            tileColor: const Color(0xFF151822),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Text('Уровень $levelIndex', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
            trailing: const Icon(Icons.play_arrow, color: Colors.white70),
            onTap: () => _startLevel(levelIndex),
          );
        },
      ),
    );
  }
}
