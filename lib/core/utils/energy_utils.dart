// Unified energy regeneration logic.
// All screens must use this single implementation to avoid drift.

class EnergyUtils {
  EnergyUtils._();

  /// Recompute energy based on elapsed time since [lastUpdateAt].
  /// Returns a new energy map with updated `current` and `lastUpdateAt`.
  static Map<String, dynamic> recompute(Map<String, dynamic> energy, int nowMs) {
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final max = (energy['max'] as num?)?.toInt() ?? 10;
    final regenRateSec = (energy['regenRateSec'] as num?)?.toInt() ?? 1200;
    final lastUpdateAt = (energy['lastUpdateAt'] as num?)?.toInt() ?? nowMs;

    if (cur >= max) {
      return {
        'current': cur,
        'max': max,
        'regenRateSec': regenRateSec,
        'lastUpdateAt': lastUpdateAt,
      };
    }

    final elapsedSec = ((nowMs - lastUpdateAt) / 1000).floor();
    if (elapsedSec <= 0) {
      return {
        'current': cur,
        'max': max,
        'regenRateSec': regenRateSec,
        'lastUpdateAt': lastUpdateAt,
      };
    }

    final gained = elapsedSec ~/ regenRateSec;
    if (gained <= 0) {
      return {
        'current': cur,
        'max': max,
        'regenRateSec': regenRateSec,
        'lastUpdateAt': lastUpdateAt,
      };
    }

    final newCur = (cur + gained).clamp(0, max);
    // Advance lastUpdateAt by exactly the seconds consumed (additive approach).
    // This avoids losing fractional regen progress.
    final usedSec = gained * regenRateSec;
    final newLast = lastUpdateAt + usedSec * 1000;

    return {
      'current': newCur,
      'max': max,
      'regenRateSec': regenRateSec,
      'lastUpdateAt': newLast,
    };
  }

  /// Seconds until the next energy point regenerates. 0 if full.
  static int nextRegenInSec(Map<String, dynamic> energy, int nowMs) {
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final max = (energy['max'] as num?)?.toInt() ?? 10;
    final regenRateSec = (energy['regenRateSec'] as num?)?.toInt() ?? 1200;
    final lastUpdateAt = (energy['lastUpdateAt'] as num?)?.toInt() ?? nowMs;
    if (cur >= max) return 0;
    final elapsedSec = ((nowMs - lastUpdateAt) / 1000).floor();
    final into = elapsedSec % regenRateSec;
    return (regenRateSec - into).clamp(0, regenRateSec);
  }

  /// Convenience wrapper returning a [Duration].
  static Duration nextRegenDuration(Map<String, dynamic> energy, int nowMs) =>
      Duration(seconds: nextRegenInSec(energy, nowMs));
}
