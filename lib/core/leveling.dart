class Leveling {
  // XP needed to go from level N -> N+1 (1..100).
  static const List<int> xpToNextByLevel = [
    0,
    500,
    800,
    857,
    916,
    978,
    1042,
    1109,
    1178,
    1250,
    1325,
    1403,
    1484,
    1568,
    1656,
    1747,
    1842,
    1941,
    2044,
    2151,
    2262,
    2377,
    2497,
    2622,
    2752,
    2887,
    3027,
    3173,
    3325,
    3483,
    3647,
    3818,
    3996,
    4181,
    4373,
    4573,
    4781,
    4997,
    5222,
    5456,
    5699,
    5952,
    6215,
    6489,
    6774,
    7070,
    7378,
    7698,
    8031,
    8377,
    8737,
    9112,
    9502,
    9907,
    10328,
    10766,
    11222,
    11696,
    12189,
    12701,
    13234,
    13788,
    14364,
    14963,
    15587,
    16235,
    16909,
    17610,
    18339,
    19098,
    19887,
    20707,
    21560,
    22447,
    23370,
    24329,
    25328,
    26366,
    27446,
    28569,
    29732,
    30946,
    32210,
    33523,
    34889,
    36310,
    37787,
    39324,
    40922,
    42583,
    44311,
    46109,
    47978,
    49922,
    51943,
    54044,
    56230,
    58504,
    60871,
    63331,
    65889,
  ];

  static LevelingProgress computeFromTotalXp(int totalXp) {
    var xp = totalXp;
    var level = 1;
    final maxLevel = xpToNextByLevel.length - 1;

    while (level < maxLevel) {
      final need = xpToNextByLevel[level];
      if (xp < need) break;
      xp -= need;
      level += 1;
    }

    final nextNeed = level < maxLevel ? xpToNextByLevel[level] : 0;
    return LevelingProgress(
      level: level,
      xpInLevel: xp,
      xpToNext: nextNeed,
    );
  }
}

class LevelingProgress {
  final int level;
  final int xpInLevel;
  final int xpToNext;

  const LevelingProgress({
    required this.level,
    required this.xpInLevel,
    required this.xpToNext,
  });
}
