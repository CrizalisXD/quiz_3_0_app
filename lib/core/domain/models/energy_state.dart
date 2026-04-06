class EnergyState {
  final int current;
  final int max;
  final int regenRateSec;
  final int lastUpdateAtMs;

  const EnergyState({
    required this.current,
    required this.max,
    required this.regenRateSec,
    required this.lastUpdateAtMs,
  });

  EnergyState copyWith({
    int? current,
    int? max,
    int? regenRateSec,
    int? lastUpdateAtMs,
  }) => EnergyState(
        current: current ?? this.current,
        max: max ?? this.max,
        regenRateSec: regenRateSec ?? this.regenRateSec,
        lastUpdateAtMs: lastUpdateAtMs ?? this.lastUpdateAtMs,
      );
}

