// Shared avatar path resolution.
// Centralised so every screen uses the same logic.

class AvatarUtils {
  AvatarUtils._();

  /// Resolve an [avatarId] (e.g. `"explorer_01"`) to a real asset path
  /// like `assets/ui/avatars/explorer/1.png`.
  ///
  /// [roleId] is an optional fallback when the regex cannot extract the
  /// role from the id string.
  static String assetPath(String avatarId, [String? roleId]) {
    // Already in folder/num format
    if (avatarId.contains('/')) {
      return 'assets/ui/avatars/$avatarId.png';
    }

    // Normalise zero-padded suffix: explorer_01 → explorer_1
    final normalized = avatarId.replaceAll(RegExp(r'_0(?=\d)'), '_');
    final m = RegExp(r'^([a-z_]+)[_-]?(\d+)$').firstMatch(normalized);
    if (m != null) {
      final folder = folderForRole(m.group(1) ?? (roleId ?? 'explorer'));
      final num = m.group(2) ?? '1';
      return 'assets/ui/avatars/$folder/$num.png';
    }

    // Fallback: use roleId if available
    if (roleId != null) {
      return 'assets/ui/avatars/${folderForRole(roleId)}/1.png';
    }
    return 'assets/ui/avatars/$avatarId.png';
  }

  /// Map a game-role id to the actual folder name inside assets/ui/avatars/.
  ///
  /// Game roles:     explorer, scientist, adventurer, time_traveler
  /// Asset folders:  explorer, scholar,   strategist, time_traveler
  static String folderForRole(String roleId) {
    switch (roleId) {
      case 'explorer':
        return 'explorer';
      case 'scientist':
      case 'scholar':
        return 'scholar';
      case 'adventurer':
      case 'strategist':
        return 'strategist';
      case 'time_traveler':
        return 'time_traveler';
      default:
        return roleId;
    }
  }

  /// Standard 4-avatar ids for a given role.
  static List<String> idsForRole(String roleId) => [
        '${roleId}_01',
        '${roleId}_02',
        '${roleId}_03',
        '${roleId}_04',
      ];
}
