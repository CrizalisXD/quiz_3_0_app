import 'package:quiz_3_0_app/core/config/game_config.dart';
import 'package:quiz_3_0_app/core/repositories/profile_repository.dart';
import 'package:quiz_3_0_app/core/utils/energy_utils.dart';

class EconomyRepository {
  EconomyRepository._();
  static final EconomyRepository instance = EconomyRepository._();

  Future<Map<String, dynamic>> getSnapshot() => ProfileRepository.instance.loadSnapshot();

  Future<void> saveSnapshot(Map<String, dynamic> snapshot) =>
      ProfileRepository.instance.saveSnapshot(snapshot);

  Future<Map<String, dynamic>> recomputeEnergyNow() async {
    final snapshot = await getSnapshot();
    final now = DateTime.now().millisecondsSinceEpoch;
    final energyRaw = (snapshot['energy'] is Map)
        ? Map<String, dynamic>.from(snapshot['energy'] as Map)
        : <String, dynamic>{};

    final energy = EnergyUtils.recompute(energyRaw, now);
    snapshot['energy'] = energy;
    await saveSnapshot(snapshot);
    return energy;
  }

  Future<bool> consumeEnergy(int amount) async {
    final snapshot = await getSnapshot();
    final now = DateTime.now().millisecondsSinceEpoch;

    final energyRaw = (snapshot['energy'] is Map)
        ? Map<String, dynamic>.from(snapshot['energy'] as Map)
        : <String, dynamic>{};

    final energy = EnergyUtils.recompute(energyRaw, now);
    final current = (energy['current'] as num?)?.toInt() ?? 0;
    final max = (energy['max'] as num?)?.toInt() ?? GameConfig.maxEnergy;

    if (current < amount) {
      return false;
    }

    energy['current'] = (current - amount).clamp(0, max);
    energy['lastUpdateAt'] = now;
    snapshot['energy'] = energy;
    await saveSnapshot(snapshot);
    return true;
  }
}
