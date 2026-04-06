import 'package:quiz_3_0_app/core/domain/models/energy_state.dart';

class ProfileSnapshotModel {
  final int schemaVersion;
  final Map<String, dynamic> character; // kept loose for now
  final Map<String, dynamic> economy; // gold/gems
  final EnergyState energy;
  final Map<String, dynamic> progress; // will be replaced by typed later
  final Map<String, dynamic> roleProgress;
  final Map<String, dynamic> achievements;

  const ProfileSnapshotModel({
    required this.schemaVersion,
    required this.character,
    required this.economy,
    required this.energy,
    required this.progress,
    required this.roleProgress,
    required this.achievements,
  });
}

