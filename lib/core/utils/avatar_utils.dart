// Shared avatar path resolution.
// Centralised so every screen uses the same logic.

class AvatarUtils {
  AvatarUtils._();

  // role_01 / role-01 / role01
  // role part must not end with underscore
  static final RegExp _fullIdRx = RegExp(r'^([a-z]+(?:_[a-z]+)*)[_-]?0?(\d+)$');
  static final RegExp _numOnlyRx = RegExp(r'^\d+$');

  static String _normRole(String roleId) {
    var r = roleId.trim().toLowerCase();
    r = r.replaceAll(RegExp(r'_+'), '_');
    r = r.replaceAll(RegExp(r'^_+|_+$'), '');
    switch (r) {
      case 'scholar':
        return 'scientist';
      case 'strategist':
        return 'adventurer';
      default:
        return r;
    }
  }

  static String _pad2(int n) => n.toString().padLeft(2, '0');

  /// Normalize any avatar id to canonical form: `<role>_NN`.
  ///
  /// Supports legacy values:
  /// - `1`, `2`, `3`, `4` (+ optional [roleId] fallback)
  /// - `explorer_1` / `explorer_01`
  /// - `explorer/1`
  static String canonicalId(String avatarId, [String? roleId]) {
    final raw = avatarId.trim().toLowerCase();
    if (raw.isEmpty) {
      final role = _normRole(roleId ?? 'explorer');
      return '${role}_01';
    }

    if (raw.contains('/')) {
      final parts = raw.split('/');
      if (parts.length == 2) {
        final role = _normRole(parts.first);
        final n = int.tryParse(parts.last) ?? 1;
        final clamped = n.clamp(1, 99);
        return '${role}_${_pad2(clamped)}';
      }
    }

    final full = _fullIdRx.firstMatch(raw);
    if (full != null) {
      final role = _normRole(full.group(1) ?? (roleId ?? 'explorer'));
      final n = int.tryParse(full.group(2) ?? '1') ?? 1;
      final clamped = n.clamp(1, 99);
      return '${role}_${_pad2(clamped)}';
    }

    // Legacy: "time_traveler__01" or other accidental duplicate separators.
    final squashed = raw.replaceAll(RegExp(r'_+'), '_');
    final full2 = _fullIdRx.firstMatch(squashed);
    if (full2 != null) {
      final role = _normRole(full2.group(1) ?? (roleId ?? 'explorer'));
      final n = int.tryParse(full2.group(2) ?? '1') ?? 1;
      final clamped = n.clamp(1, 99);
      return '${role}_${_pad2(clamped)}';
    }

    if (_numOnlyRx.hasMatch(raw)) {
      final role = _normRole(roleId ?? 'explorer');
      final n = int.tryParse(raw) ?? 1;
      final clamped = n.clamp(1, 99);
      return '${role}_${_pad2(clamped)}';
    }

    final role = _normRole(roleId ?? 'explorer');
    return '${role}_01';
  }

  /// Resolve an [avatarId] (e.g. `"explorer_01"`) to a real asset path
  /// like `assets/ui/avatars/explorer/1.png`.
  ///
  /// [roleId] is an optional fallback when the regex cannot extract the
  /// role from the id string.
  static String assetPath(String avatarId, [String? roleId]) {
    final id = canonicalId(avatarId, roleId);
    final m = _fullIdRx.firstMatch(id);
    final role = m?.group(1) ?? _normRole(roleId ?? 'explorer');
    final n = int.tryParse(m?.group(2) ?? '1') ?? 1;
    return 'assets/ui/avatars/${folderForRole(role)}/$n.png';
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
        '${_normRole(roleId)}_01',
        '${_normRole(roleId)}_02',
        '${_normRole(roleId)}_03',
        '${_normRole(roleId)}_04',
      ];
}
