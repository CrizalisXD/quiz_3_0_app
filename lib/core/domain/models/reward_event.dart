class RewardEvent {
  final String kind; // e.g., level_completed, achievement_claimed
  final Map<String, dynamic> payload;

  const RewardEvent({required this.kind, required this.payload});
}

