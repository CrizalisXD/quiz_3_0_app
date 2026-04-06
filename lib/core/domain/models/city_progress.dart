import 'level_result_node.dart';

class CityProgress {
  final bool isUnlocked;
  final Map<int, LevelResultNode> levels; // key: 1..N
  final int completionPct; // 0..100

  const CityProgress({
    required this.isUnlocked,
    required this.levels,
    required this.completionPct,
  });
}

