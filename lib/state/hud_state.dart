class HudState {
  final int gold;
  final int xp;
  final int xpToNextLevel;

  const HudState({
    required this.gold,
    required this.xp,
    required this.xpToNextLevel,
  });

  HudState copyWith({
    int? gold,
    int? xp,
    int? xpToNextLevel,
  }) {
    return HudState(
      gold: gold ?? this.gold,
      xp: xp ?? this.xp,
      xpToNextLevel: xpToNextLevel ?? this.xpToNextLevel,
    );
  }
}
