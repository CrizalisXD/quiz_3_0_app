import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/core/utils/avatar_utils.dart';

/// ============
/// ROUTES (см. "Общая схема маршрутов")
/// ============
class AppRoutes {
  static const home = '/home';
  static const createCharacter = '/create-character';
}

/// ============
/// Role model (Экран создания персонажа.md)
/// ============
class RoleDef {
  final String roleId; // explorer | scientist | adventurer | time_traveler
  final String title;
  final String desc;
  final String iconAsset; // optional (PNG)
  final List<String> avatarIds; // 4 ids строго привязаны к роли

  const RoleDef({
    required this.roleId,
    required this.title,
    required this.desc,
    required this.iconAsset,
    required this.avatarIds,
  });
}

/// ============
/// Local profile snapshot helper
/// (profileSnapshot — источник истины в MVP local-only)
/// ============
class LocalProfileStore {
  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<Map<String, dynamic>> readSnapshot() async {
    final p = await _prefs;
    final raw = p.getString(StorageKeys.profileSnapshotJson);
    if (raw == null || raw.isEmpty) {
      // создаём минимальный snapshot по SyncPolicy_LocalOnly.md
      final now = DateTime.now().millisecondsSinceEpoch;
      final snap = <String, dynamic>{
        'schemaVersion': 1,
        'character': {},
        'economy': {'gold': 0, 'gems': 0},
        'energy': {
          'current': 10,
          'max': 10,
          'regenRateSec': 1200,
          'lastUpdateAt': now
        },
        'progress': {'cities': {}},
        'roleProgress': {},
        'achievements': {},
      };
      await p.setString(StorageKeys.profileSnapshotJson,
          jsonEncode({'profileSnapshot': snap}));
      return snap;
    }

    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['profileSnapshot'] is Map) {
      return Map<String, dynamic>.from(decoded['profileSnapshot'] as Map);
    }
    if (decoded is Map<String, dynamic>) return decoded;
    return <String, dynamic>{};
  }

  Future<void> writeSnapshot(Map<String, dynamic> snapshot) async {
    final p = await _prefs;
    await p.setString(StorageKeys.profileSnapshotJson,
        jsonEncode({'profileSnapshot': snapshot}));
  }

  Future<bool> hasCharacter() async {
    final snap = await readSnapshot();
    final c = snap['character'];
    if (c is! Map) return false;
    final id = c['characterId'];
    return id is String && id.isNotEmpty;
  }

  Future<void> writeDraft(Map<String, dynamic> draft) async {
    final p = await _prefs;
    await p.setString(StorageKeys.characterDraftJson, jsonEncode(draft));
  }

  Future<Map<String, dynamic>?> readDraft() async {
    final p = await _prefs;
    final s = p.getString(StorageKeys.characterDraftJson);
    if (s == null || s.isEmpty) return null;
    try {
      final d = jsonDecode(s);
      if (d is Map) return Map<String, dynamic>.from(d);
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearDraft() async {
    final p = await _prefs;
    await p.remove(StorageKeys.characterDraftJson);
  }
}

/// =======================
/// INTEGRATION POINT: CharacterFacade (обязательно под проект)
/// - hasCharacter(): реальная проверка "есть персонаж"
/// - getRoleId(): взять роль из профиля/персонажа (если уже есть)
/// =======================
abstract class CharacterFacade {
  Future<bool> hasCharacter();
  Future<String?> getRoleId();
}

class _LocalOnlyCharacterFacade implements CharacterFacade {
  final LocalProfileStore store;
  _LocalOnlyCharacterFacade(this.store);

  @override
  Future<bool> hasCharacter() => store.hasCharacter();

  @override
  Future<String?> getRoleId() async {
    final snap = await store.readSnapshot();
    final c = snap['character'];
    if (c is! Map) return null;
    final roleId = c['roleId'];
    return roleId is String && roleId.isNotEmpty ? roleId : null;
  }
}

/// Подмените на вашу реализацию (например через current_user.dart / репозиторий профиля)
final CharacterFacade Function() characterFacadeProvider =
    () => _LocalOnlyCharacterFacade(LocalProfileStore());

/// ============
/// UI State
/// ============
enum CreateCharUiState { init, idle, loading, error }

class CreateCharacterScreen extends StatefulWidget {
  const CreateCharacterScreen({super.key});

  @override
  State<CreateCharacterScreen> createState() => _CreateCharacterScreenState();
}

class _CreateCharacterScreenState extends State<CreateCharacterScreen> {
  static const List<String> _roleIds = <String>[
    'explorer',
    'scientist',
    'adventurer',
    'time_traveler',
  ];

  final _store = LocalProfileStore();
  final CharacterFacade _characterFacade = characterFacadeProvider();

  final _name = TextEditingController();
  CreateCharUiState _state = CreateCharUiState.init;

  String? _errorTop;

  RoleDef? _selectedRole;
  String? _selectedAvatarId;
  bool _isEditMode = false;
  Set<String> _unlockedAvatars = <String>{};

  bool get _busy => _state == CreateCharUiState.loading;

  bool _isAvatarUnlocked(String avatarId) {
    if (!_isEditMode) return true;
    return _unlockedAvatars.contains(avatarId);
  }

  String? _firstUnlockedInRole(RoleDef role) {
    for (final id in role.avatarIds) {
      if (_isAvatarUnlocked(id)) return id;
    }
    return null;
  }

  // 4 роли (Экран создания персонажа.md)
  late final List<RoleDef> _roles = [
    RoleDef(
      roleId: 'explorer',
      title: 'Исследователь',
      desc: 'Лёгкий старт, комфорт первого прохождения.',
      iconAsset: 'assets/ui/icons/explorer.png', // FIX (было assets/roles/...)
      avatarIds: AvatarUtils.idsForRole('explorer'),
    ),
    RoleDef(
      roleId: 'scientist',
      title: 'Учёный',
      desc: 'Точность, серии правильных ответов, логика.',
      iconAsset: 'assets/ui/icons/scientist.png', // FIX
      avatarIds: AvatarUtils.idsForRole('scientist'),
    ),
    RoleDef(
      roleId: 'adventurer',
      title: 'Авантюрист',
      desc: 'Риск и повышенные награды за мастерство.',
      iconAsset: 'assets/ui/icons/adventurer.png', // FIX
      avatarIds: AvatarUtils.idsForRole('adventurer'),
    ),
    RoleDef(
      roleId: 'time_traveler',
      title: 'Путешественник во времени',
      desc: 'Прошлое, настоящее, будущее — нестандартные бонусы.',
      iconAsset: 'assets/ui/icons/time_traveler.png', // FIX
      avatarIds: AvatarUtils.idsForRole('time_traveler'),
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    final args = ModalRoute.of(context)?.settings.arguments;
    _isEditMode = args is Map && args['edit'] == true;

    // Если персонаж уже есть — экран не показываем (Экран создания персонажа.md)
    final hasChar = await _characterFacade.hasCharacter();
    if (!mounted) return;

    if (hasChar && !_isEditMode) {
      Navigator.of(context)
          .pushNamedAndRemoveUntil(AppRoutes.home, (_) => false);
      return;
    }

    if (_isEditMode && hasChar) {
      final snap = await _store.readSnapshot();
      if (!mounted) return;
      final c = (snap['character'] is Map)
          ? Map<String, dynamic>.from(snap['character'] as Map)
          : <String, dynamic>{};
      final currentName = c['name'];
      final currentRole = c['roleId'];
      final currentAvatar = c['avatarId'];
      if (currentName is String && currentName.trim().isNotEmpty) {
        _name.text = currentName.trim();
      }
      if (currentRole is String) {
        _selectedRole = _roles.firstWhere(
          (r) => r.roleId == currentRole,
          orElse: () => _roles.first,
        );
      }
      if (currentAvatar is String) {
        final role = _selectedRole?.roleId ?? 'explorer';
        _selectedAvatarId = AvatarUtils.canonicalId(currentAvatar, role);
      }
      if (_selectedRole != null) {
        _selectedAvatarId ??= _selectedRole!.avatarIds.first;
      }

      final cosmetics = (snap['cosmetics'] is Map)
          ? Map<String, dynamic>.from(snap['cosmetics'] as Map)
          : <String, dynamic>{};
      final rawUnlocked = (cosmetics['unlockedAvatars'] is List)
          ? List<String>.from(cosmetics['unlockedAvatars'] as List)
          : <String>[];
      final normalizedUnlocked = <String>{};
      for (final id in rawUnlocked) {
        if (_selectedRole != null) {
          normalizedUnlocked
              .add(AvatarUtils.canonicalId(id, _selectedRole!.roleId));
        } else {
          normalizedUnlocked.add(AvatarUtils.canonicalId(id));
        }
      }
      if (_selectedAvatarId != null && _selectedRole != null) {
        normalizedUnlocked.add(
            AvatarUtils.canonicalId(_selectedAvatarId!, _selectedRole!.roleId));
      }
      _unlockedAvatars = normalizedUnlocked;
    }

    // Восстановить черновик только в create mode (в edit mode берём live character).
    if (!_isEditMode) {
      final draft = await _store.readDraft();
      if (!mounted) return;

      if (draft != null) {
        final n = draft['name'];
        final roleId = draft['roleId'];
        final avatarId = draft['avatarId'];
        if (n is String) _name.text = n;
        if (roleId is String) {
          _selectedRole = _roles.firstWhere(
            (r) => r.roleId == roleId,
            orElse: () => _roles.first,
          );
        }
        if (avatarId is String) {
          final role = _selectedRole?.roleId ?? 'explorer';
          _selectedAvatarId = AvatarUtils.canonicalId(avatarId, role);
        }
      } else {
        // если черновика нет — можно подтянуть роль из профиля/персонажа (если система ее задаёт заранее)
        final roleId = await _characterFacade.getRoleId();
        if (!mounted) return;
        if (roleId != null && roleId.isNotEmpty) {
          _selectedRole = _roles.firstWhere(
            (r) => r.roleId == roleId,
            orElse: () => _roles.first,
          );
          _selectedAvatarId ??= _selectedRole!.avatarIds.first;
        }
      }
    } else {
      // если черновика нет — можно подтянуть роль из профиля/персонажа (если система ее задаёт заранее)
      _selectedRole ??= _roles.first;
      _selectedAvatarId ??= _selectedRole!.avatarIds.first;
    }

    if (_selectedRole != null) {
      final canonical = AvatarUtils.canonicalId(
        _selectedAvatarId ?? _selectedRole!.avatarIds.first,
        _selectedRole!.roleId,
      );
      _selectedAvatarId = _selectedRole!.avatarIds.contains(canonical)
          ? canonical
          : _selectedRole!.avatarIds.first;
      if (_isEditMode &&
          _selectedAvatarId != null &&
          !_isAvatarUnlocked(_selectedAvatarId!)) {
        final firstUnlocked = _firstUnlockedInRole(_selectedRole!);
        if (firstUnlocked != null) {
          _selectedAvatarId = firstUnlocked;
        }
      }
    }

    setState(() => _state = CreateCharUiState.idle);
  }

  bool _isValidName(String s) {
    final t = s.trim();
    if (t.length < 2 || t.length > 16) return false;
    // запрет управляющих символов
    if (RegExp(r'[\x00-\x1F\x7F]').hasMatch(t)) return false;
    return true;
  }

  bool get _canSubmit {
    final okName = _isValidName(_name.text);
    final okRole = _selectedRole != null;
    final okAvatar = _selectedAvatarId != null &&
        (_selectedRole?.avatarIds.contains(_selectedAvatarId) ?? false);
    final unlocked = !_isEditMode ||
        (_selectedAvatarId != null && _isAvatarUnlocked(_selectedAvatarId!));
    return !_busy && okName && okRole && okAvatar && unlocked;
  }

  void _selectRole(RoleDef role) {
    if (_busy) return;
    setState(() {
      _selectedRole = role;
      // при смене роли — сбросить аватар на первый, если текущий не принадлежит роли
      if (_selectedAvatarId == null ||
          !role.avatarIds.contains(_selectedAvatarId)) {
        if (_isEditMode) {
          final firstUnlocked = _firstUnlockedInRole(role);
          _selectedAvatarId = firstUnlocked ?? role.avatarIds.first;
        } else {
          _selectedAvatarId = role.avatarIds.first;
        }
      }
      _errorTop = null;
    });

    _store.writeDraft({
      'name': _name.text.trim(),
      'roleId': _selectedRole!.roleId,
      'avatarId': _selectedAvatarId!,
    });
  }

  void _selectAvatar(String avatarId) {
    if (_busy) return;
    if (_selectedRole == null) return;

    final canonical = AvatarUtils.canonicalId(avatarId, _selectedRole!.roleId);
    if (!_selectedRole!.avatarIds.contains(canonical)) return;
    if (_isEditMode && !_isAvatarUnlocked(canonical)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Этот аватар заблокирован. Откройте его в Магазине.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _selectedAvatarId = canonical;
      _errorTop = null;
    });

    _store.writeDraft({
      'name': _name.text.trim(),
      'roleId': _selectedRole!.roleId,
      'avatarId': _selectedAvatarId!,
    });
  }

  void _randomName() {
    if (_busy) return;
    const pool = [
      'Алекс',
      'Мира',
      'Кира',
      'Лев',
      'Ника',
      'Итан',
      'Саша',
      'Рина',
      'Марс',
      'Элли',
      'Дан',
      'Луна',
      'Ирис',
      'Рок',
      'Тая',
      'Флинн',
      'Эва',
      'Орион'
    ];
    final r = Random();
    setState(() {
      _name.text = pool[r.nextInt(pool.length)];
      _errorTop = null;
    });
    _store.writeDraft({
      'name': _name.text.trim(),
      'roleId': _selectedRole?.roleId,
      'avatarId': _selectedAvatarId,
    });
  }

  String _newCharacterId() {
    final r = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return 'c_' +
        List.generate(12, (_) => chars[r.nextInt(chars.length)]).join();
  }

  Future<void> _onSubmit() async {
    if (!_canSubmit) return;

    setState(() {
      _state = CreateCharUiState.loading;
      _errorTop = null;
    });

    try {
      final snap = await _store.readSnapshot();

      // idempotency: если уже создан — Home (как 409 на сервере)
      final c = snap['character'];
      if (c is Map &&
          c['characterId'] is String &&
          (c['characterId'] as String).isNotEmpty) {
        if (_isEditMode) {
          // edit mode: update existing character instead of redirecting.
        } else {
          if (!mounted) return;
          Navigator.of(context)
              .pushNamedAndRemoveUntil(AppRoutes.home, (_) => false);
          return;
        }
      }

      final now = DateTime.now().millisecondsSinceEpoch;

      final role = _selectedRole!;
      final avatarId = _selectedAvatarId!;
      final existing = (snap['character'] is Map)
          ? Map<String, dynamic>.from(snap['character'] as Map)
          : <String, dynamic>{};

      final character = <String, dynamic>{
        'characterId': (existing['characterId'] as String?)?.isNotEmpty == true
            ? existing['characterId']
            : _newCharacterId(),
        'name': _name.text.trim(),
        'avatarId': avatarId,
        'roleId': role.roleId,
        'createdAt': existing['createdAt'] ?? now,
      };

      snap['character'] = character;
      final cosmetics = (snap['cosmetics'] is Map)
          ? Map<String, dynamic>.from(snap['cosmetics'] as Map)
          : <String, dynamic>{};
      if (_isEditMode) {
        final currentUnlocked = (cosmetics['unlockedAvatars'] is List)
            ? List<String>.from(cosmetics['unlockedAvatars'] as List)
            : <String>[];
        final normalized = <String>{
          for (final id in currentUnlocked) AvatarUtils.canonicalId(id),
        };
        normalized.add(avatarId);
        cosmetics['unlockedAvatars'] = normalized.toList();
      } else {
        // При создании профиля бесплатен только выбранный аватар.
        cosmetics['unlockedAvatars'] = <String>[avatarId];
      }
      snap['cosmetics'] = cosmetics;

      // гарантируем наличие базовых разделов (на случай если snapshot был старый/битый)
      snap['economy'] ??= {'gold': 0, 'gems': 0};
      snap['energy'] ??= {
        'current': 10,
        'max': 10,
        'regenRateSec': 1200,
        'lastUpdateAt': now
      };
      snap['progress'] ??= {'cities': {}};
      // Ensure full role progress contract exists from first character save.
      final existingRoleProgress = (snap['roleProgress'] is Map)
          ? Map<String, dynamic>.from(snap['roleProgress'] as Map)
          : <String, dynamic>{};
      final roles = (existingRoleProgress['roles'] is Map)
          ? Map<String, dynamic>.from(existingRoleProgress['roles'] as Map)
          : <String, dynamic>{};
      for (final roleId in _roleIds) {
        roles.putIfAbsent(
          roleId,
          () => <String, dynamic>{
            'roleLevel': 1,
            'skillPoints': 0,
            'paths': <String, dynamic>{
              'A': <String, dynamic>{},
              'B': <String, dynamic>{},
              'C': <String, dynamic>{},
            },
          },
        );
      }
      existingRoleProgress['activeRoleId'] = role.roleId;
      existingRoleProgress['roles'] = roles;
      snap['roleProgress'] = existingRoleProgress;
      snap['achievements'] ??= {};
      snap['schemaVersion'] ??= 1;

      await _store.writeSnapshot(snap);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        StorageKeys.roleProgressJson,
        jsonEncode(snap['roleProgress']),
      );
      await _store.clearDraft();

      if (!mounted) return;

      Navigator.of(context)
          .pushNamedAndRemoveUntil(AppRoutes.home, (_) => false);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = CreateCharUiState.error;
        _errorTop = 'Не удалось сохранить персонажа. Попробуйте ещё раз.';
      });
      // остаёмся на экране + черновик уже записан
      setState(() => _state = CreateCharUiState.idle);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_state == CreateCharUiState.init) {
      return const Scaffold(
        backgroundColor: Color(0xFF0E0F12),
        body: SafeArea(
          child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }

    final role = _selectedRole;
    final avatarId = _selectedAvatarId;

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Создай путешественника',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Выбери роль — она влияет на внешний вид профиля и механику игры',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),

                if (_errorTop != null) ...[
                  _InfoBox(text: _errorTop!),
                  const SizedBox(height: 12),
                ],

                // 4.1 Preview + Name
                _Card(
                  child: Row(
                    children: [
                      _AvatarPreview(
                        avatarAsset: avatarId != null
                            ? _avatarAssetPath(avatarId)
                            : null,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Имя',
                              style: TextStyle(
                                  color: Colors.white70,
                                  fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _name,
                              enabled: !_busy,
                              onChanged: (_) => _store.writeDraft({
                                'name': _name.text.trim(),
                                'roleId': _selectedRole?.roleId,
                                'avatarId': _selectedAvatarId,
                              }),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800),
                              decoration: InputDecoration(
                                hintText: 'Введите имя',
                                hintStyle: const TextStyle(
                                    color: Colors.white38,
                                    fontWeight: FontWeight.w700),
                                filled: true,
                                fillColor: const Color(0xFF0F1320),
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 14),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                      color: Color(0x22FFFFFF)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                      color: Color(0x22FFFFFF)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                      color: Color(0x44B9A6FF)),
                                ),
                                suffixIcon: IconButton(
                                  onPressed: _busy ? null : _randomName,
                                  icon: const Icon(Icons.casino,
                                      color: Colors.white70),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '2–16 символов',
                              style: TextStyle(
                                color: _isValidName(_name.text) ||
                                        _name.text.trim().isEmpty
                                    ? Colors.white38
                                    : const Color(0xFFFF6B6B),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // 4.2 Roles 2x2
                const Text('Роль',
                    style: TextStyle(
                        color: Colors.white70, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _roles.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.35,
                  ),
                  itemBuilder: (_, i) {
                    final r = _roles[i];
                    final selected = role?.roleId == r.roleId;
                    return _RoleCard(
                      role: r,
                      selected: selected,
                      onTap: () => _selectRole(r),
                    );
                  },
                ),

                const SizedBox(height: 14),

                // 4.3 Avatars strip (4 per role)
                const Text('Внешность',
                    style: TextStyle(
                        color: Colors.white70, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                _Card(
                  child: SizedBox(
                    height: 74,
                    child: role == null
                        ? const Center(
                            child: Text(
                              'Сначала выбери роль',
                              style: TextStyle(
                                  color: Colors.white54,
                                  fontWeight: FontWeight.w700),
                            ),
                          )
                        : ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: role.avatarIds.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 10),
                            itemBuilder: (_, idx) {
                              final id = role.avatarIds[idx];
                              final isSel = id == avatarId;
                              return _MiniAvatar(
                                assetPath: _avatarAssetPath(id),
                                selected: isSel,
                                locked: _isEditMode && !_isAvatarUnlocked(id),
                                onTap: () => _selectAvatar(id),
                              );
                            },
                          ),
                  ),
                ),

                const SizedBox(height: 16),

                // 4.4 CTA
                _PrimaryButton(
                  text: _busy ? 'Сохраняем…' : 'Начать путешествие',
                  enabled: _canSubmit,
                  onTap: _onSubmit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // FIX #7/#8: Delegate to shared AvatarUtils (with roleId fallback)
  String _avatarAssetPath(String avatarId) {
    final roleId = _selectedRole?.roleId ?? 'explorer';
    return AvatarUtils.assetPath(avatarId, roleId);
  }
}

/// ===== UI components =====

class _Card extends StatelessWidget {
  final Widget child;
  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151822),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x22FFFFFF)),
        boxShadow: const [
          BoxShadow(
              blurRadius: 18, offset: Offset(0, 10), color: Color(0x66000000)),
        ],
      ),
      child: child,
    );
  }
}

class _InfoBox extends StatelessWidget {
  final String text;
  const _InfoBox({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1C2130),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Text(text,
          style: const TextStyle(
              color: Colors.white70, fontWeight: FontWeight.w700)),
    );
  }
}

class _AvatarPreview extends StatelessWidget {
  final String? avatarAsset;

  const _AvatarPreview({required this.avatarAsset});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 78,
      height: 78,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
            colors: [Color(0xFFB9A6FF), Color(0xFF7F5CFF)]),
        boxShadow: const [
          BoxShadow(
              blurRadius: 16, offset: Offset(0, 8), color: Color(0x44000000)),
        ],
      ),
      child: ClipOval(
        child: Container(
          color: const Color(0xFF0F1320),
          child: avatarAsset == null
              ? const Center(
                  child: Icon(Icons.person, color: Colors.white70, size: 34))
              : Image.asset(
                  avatarAsset!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) {
                    assert(() {
                      debugPrint('Missing avatar asset: $avatarAsset');
                      return true;
                    }());
                    return const Center(
                      child:
                          Icon(Icons.person, color: Colors.white70, size: 34),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final RoleDef role;
  final bool selected;
  final VoidCallback onTap;

  const _RoleCard({
    required this.role,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final border = selected ? const Color(0xFFB9A6FF) : const Color(0x22FFFFFF);
    final bg = selected ? const Color(0xFF1B1E2B) : const Color(0xFF121523);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: selected ? 1.6 : 1),
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: const Color(0xFF0F1320),
                border: Border.all(color: const Color(0x22FFFFFF)),
              ),
              child: Image.asset(
                role.iconAsset,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) =>
                    const Icon(Icons.auto_awesome, color: Colors.white70),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(role.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  Text(
                    role.desc,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniAvatar extends StatelessWidget {
  final String assetPath;
  final bool selected;
  final bool locked;
  final VoidCallback onTap;

  const _MiniAvatar({
    required this.assetPath,
    required this.selected,
    required this.locked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final border = selected ? const Color(0xFFB9A6FF) : const Color(0x22FFFFFF);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 58,
        height: 58,
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: selected ? 1.6 : 1),
          color: const Color(0xFF0F1320),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.asset(
                assetPath,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) {
                  assert(() {
                    debugPrint('Missing avatar asset: $assetPath');
                    return true;
                  }());
                  return const Center(
                    child: Icon(Icons.person, color: Colors.white70),
                  );
                },
              ),
              if (locked)
                Container(
                  color: const Color(0x88000000),
                  child: const Center(
                    child: Icon(Icons.lock, color: Colors.white70, size: 18),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  final String text;
  final bool enabled;
  final VoidCallback onTap;

  const _PrimaryButton(
      {required this.text, required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: enabled ? 1 : 0.45,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
                colors: [Color(0xFFB9A6FF), Color(0xFF7F5CFF)]),
            boxShadow: const [
              BoxShadow(
                  blurRadius: 18,
                  offset: Offset(0, 10),
                  color: Color(0x33000000)),
            ],
          ),
          child: Center(
            child: Text(
              text,
              style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 16),
            ),
          ),
        ),
      ),
    );
  }
}
