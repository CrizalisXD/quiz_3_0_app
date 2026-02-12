import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:quiz_3_0_app/core/app_state.dart';
import 'package:quiz_3_0_app/core/storage_keys.dart';
import 'package:quiz_3_0_app/core/utils/avatar_utils.dart';
import 'package:quiz_3_0_app/core/utils/energy_utils.dart';

class ShopScreen extends ConsumerStatefulWidget {
  static const routeName = '/shop';

  const ShopScreen({super.key});

  @override
  ConsumerState<ShopScreen> createState() => _ShopScreenState();
}

enum _ShopTab { energy, currency, cosmetics }

class ShopScreenArgs {
  final _ShopTab initialTab;
  final bool fromEnergyZero; // soft-block banner
  final String? focus; // energy|gold|gems (для подсветки/скролла)

  const ShopScreenArgs({
    required this.initialTab,
    required this.fromEnergyZero,
    required this.focus,
  });

  static ShopScreenArgs parse(Object? raw) {
    // поддержка старых вызовов:
    // 1) String focusTab: 'gold'|'gems'|'energy'
    if (raw is String) {
      final f = raw;
      if (f == 'energy') return const ShopScreenArgs(initialTab: _ShopTab.energy, fromEnergyZero: true, focus: 'energy');
      if (f == 'gold') return const ShopScreenArgs(initialTab: _ShopTab.currency, fromEnergyZero: false, focus: 'gold');
      if (f == 'gems') return const ShopScreenArgs(initialTab: _ShopTab.currency, fromEnergyZero: false, focus: 'gems');
      return const ShopScreenArgs(initialTab: _ShopTab.energy, fromEnergyZero: false, focus: null);
    }

    // 2) Map { initialTab: 'energy'|'currency'|'cosmetics', focusTab: ..., from: 'energy_zero' }
    if (raw is Map) {
      final m = raw.cast<String, dynamic>();
      final tab = (m['initialTab'] as String?) ?? 'energy';
      final focus = (m['focusTab'] as String?) ?? (m['focus'] as String?);
      final from = (m['from'] as String?) ?? '';
      final fromEnergyZero = (m['fromEnergyZero'] == true) || from == 'energy_zero' || tab == 'energy';

      return ShopScreenArgs(
        initialTab: switch (tab) {
          'currency' => _ShopTab.currency,
          'cosmetics' => _ShopTab.cosmetics,
          _ => _ShopTab.energy,
        },
        fromEnergyZero: fromEnergyZero,
        focus: focus,
      );
    }

    return const ShopScreenArgs(initialTab: _ShopTab.energy, fromEnergyZero: false, focus: null);
  }
}

/// -------------------------
/// Local snapshot (MVP local-only)
/// -------------------------
class _ShopSnapshotStore {
  Future<SharedPreferences> get _prefs async => SharedPreferences.getInstance();

  Future<Map<String, dynamic>> readSnapshot() async {
    final p = await _prefs;
    final raw = p.getString(StorageKeys.profileSnapshotJson);
    if (raw == null || raw.isEmpty) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final snap = <String, dynamic>{
        'schemaVersion': 1,
        'character': {},
        'economy': {'gold': 0, 'gems': 0},
        'energy': {'current': 10, 'max': 10, 'regenRateSec': 1200, 'lastUpdateAt': now},
        'progress': {'cities': {}},
        'roleProgress': {},
        'achievements': {},
      };
      await p.setString(StorageKeys.profileSnapshotJson, jsonEncode({'profileSnapshot': snap}));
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
    await p.setString(StorageKeys.profileSnapshotJson, jsonEncode({'profileSnapshot': snapshot}));
  }

  // FIX #3: Delegate to unified EnergyUtils
  Map<String, dynamic> recomputeEnergy(Map<String, dynamic> energy, int nowMs) =>
      EnergyUtils.recompute(energy, nowMs);

  Duration nextEnergyIn(Map<String, dynamic> energy, int nowMs) =>
      EnergyUtils.nextRegenDuration(energy, nowMs);
}

/// -------------------------
/// Shop catalog (MVP fixed)
/// -------------------------
class _Catalog {
  static const int energyPlus1GoldPrice = 500;
  static const int energyFullGemsPrice = 10;
  static const Duration cooldown = Duration(seconds: 3);
}

class _ShopScreenState extends ConsumerState<ShopScreen> with SingleTickerProviderStateMixin {
  final _store = _ShopSnapshotStore();

  ShopScreenArgs? _args;
  bool _booted = false;

  bool _loading = true;
  Map<String, dynamic>? _snapshot;

  Timer? _ticker;

  // cooldown per productId
  final Map<String, int> _lastBuyAtMs = {};

  // для автоскролла к energy offer
  final ScrollController _energyScroll = ScrollController();
  final GlobalKey _energyOfferKey = GlobalKey();

  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);

    _ticker = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted) return;
      if (_snapshot == null) return;
      // просто перерисовать таймер; пересчёт делаем в build
      setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_booted) return;
    _booted = true;

    _args = ShopScreenArgs.parse(ModalRoute.of(context)?.settings.arguments);
    _tabController.index = switch (_args!.initialTab) {
      _ShopTab.energy => 0,
      _ShopTab.currency => 1,
      _ShopTab.cosmetics => 2,
    };

    _load();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Автоскролл к офферу энергии при приходе из energy-zero
      if (_args!.initialTab == _ShopTab.energy && (_args!.fromEnergyZero || _args!.focus == 'energy')) {
        final ctx = _energyOfferKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
        }
      }
    });
  }

  Future<void> _load() async {
    final snap = await _store.readSnapshot();
    if (!mounted) return;
    setState(() {
      _snapshot = snap;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _energyScroll.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  int _nowMs() => DateTime.now().millisecondsSinceEpoch;

  bool _cooldownOk(String productId) {
    final last = _lastBuyAtMs[productId];
    if (last == null) return true;
    return _nowMs() - last >= _Catalog.cooldown.inMilliseconds;
  }

  Duration _cooldownLeft(String productId) {
    final last = _lastBuyAtMs[productId];
    if (last == null) return Duration.zero;
    final leftMs = _Catalog.cooldown.inMilliseconds - (_nowMs() - last);
    return Duration(milliseconds: max(0, leftMs));
  }

  Future<void> _buyEnergyPlus1Gold() async {
    const productId = 'energy_plus_1_gold';
    if (!_cooldownOk(productId)) {
      _snack('Подождите ${_cooldownLeft(productId).inSeconds + 1}с');
      return;
    }

    final snap = _snapshot;
    if (snap == null) return;

    final now = _nowMs();

    final economy = (snap['economy'] is Map) ? Map<String, dynamic>.from(snap['economy'] as Map) : <String, dynamic>{};
    final energyRaw = (snap['energy'] is Map) ? Map<String, dynamic>.from(snap['energy'] as Map) : <String, dynamic>{};
    final energy = _store.recomputeEnergy(energyRaw, now);

    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final maxE = (energy['max'] as num?)?.toInt() ?? 10;
    final gold = (economy['gold'] as num?)?.toInt() ?? 0;

    if (cur >= maxE) {
      _snack('Энергия полная');
      return;
    }
    if (gold < _Catalog.energyPlus1GoldPrice) {
      _snack('Недостаточно золота');
      return;
    }

    economy['gold'] = gold - _Catalog.energyPlus1GoldPrice;
    energy['current'] = min(maxE, cur + 1);
    // lastUpdateAt оставляем как есть (чтобы реген дальше считался корректно)
    snap['economy'] = economy;
    snap['energy'] = energy;

    await _store.writeSnapshot(snap);

    if (!mounted) return;
    setState(() {
      _snapshot = snap;
      _lastBuyAtMs[productId] = now;
    });
  }

  Future<void> _buyEnergyFullGems() async {
    const productId = 'energy_full_gems';
    if (!_cooldownOk(productId)) {
      _snack('Подождите ${_cooldownLeft(productId).inSeconds + 1}с');
      return;
    }

    final snap = _snapshot;
    if (snap == null) return;

    final now = _nowMs();

    final economy = (snap['economy'] is Map) ? Map<String, dynamic>.from(snap['economy'] as Map) : <String, dynamic>{};
    final energyRaw = (snap['energy'] is Map) ? Map<String, dynamic>.from(snap['energy'] as Map) : <String, dynamic>{};
    final energy = _store.recomputeEnergy(energyRaw, now);

    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final maxE = (energy['max'] as num?)?.toInt() ?? 10;
    final gems = (economy['gems'] as num?)?.toInt() ?? 0;

    if (cur >= maxE) {
      _snack('Энергия полная');
      return;
    }
    if (gems < _Catalog.energyFullGemsPrice) {
      _snack('Недостаточно кристаллов');
      return;
    }

    economy['gems'] = gems - _Catalog.energyFullGemsPrice;
    energy['current'] = maxE;
    energy['lastUpdateAt'] = now;
    snap['economy'] = economy;
    snap['energy'] = energy;

    await _store.writeSnapshot(snap);

    if (!mounted) return;
    setState(() {
      _snapshot = snap;
      _lastBuyAtMs[productId] = now;
    });
  }

  String _fmtMmSs(Duration d) {
    final s = d.inSeconds.clamp(0, 24 * 3600);
    final mm = (s ~/ 60).toString().padLeft(2, '0');
    final ss = (s % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  // FIX #7/#8: Delegate to shared AvatarUtils
  List<String> _avatarIdsForRole(String roleId) => AvatarUtils.idsForRole(roleId);
  String _avatarAssetPath(String avatarId) => AvatarUtils.assetPath(avatarId);

  // FIX #9: Cosmetics unlock/equip helpers
  static const int _avatarUnlockCost = 200; // gold

  Set<String> _getUnlockedAvatars(Map<String, dynamic> snap) {
    final cosmetics = (snap['cosmetics'] is Map)
        ? Map<String, dynamic>.from(snap['cosmetics'] as Map)
        : <String, dynamic>{};
    final list = cosmetics['unlockedAvatars'];
    if (list is List) return list.map((e) => e.toString()).toSet();
    // Default: first avatar of the active role is free
    final char = (snap['character'] is Map) ? snap['character'] as Map : {};
    final avatarId = char['avatarId'] as String?;
    return avatarId != null ? {avatarId} : {};
  }

  String? _getEquippedAvatar(Map<String, dynamic> snap) {
    final char = (snap['character'] is Map) ? snap['character'] as Map : {};
    return char['avatarId'] as String?;
  }

  Future<void> _onAvatarTap(String avatarId) async {
    final snap = _snapshot;
    if (snap == null) return;

    final unlocked = _getUnlockedAvatars(snap);

    if (unlocked.contains(avatarId)) {
      // Equip it
      final char = (snap['character'] is Map)
          ? Map<String, dynamic>.from(snap['character'] as Map)
          : <String, dynamic>{};
      char['avatarId'] = avatarId;
      snap['character'] = char;
      await _store.writeSnapshot(snap);
      if (mounted) setState(() => _snapshot = snap);
    } else {
      // Try to purchase with gold
      final economy = (snap['economy'] is Map)
          ? Map<String, dynamic>.from(snap['economy'] as Map)
          : <String, dynamic>{};
      final gold = (economy['gold'] as num?)?.toInt() ?? 0;

      if (gold < _avatarUnlockCost) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Нужно $_avatarUnlockCost золота (у вас $gold)')),
          );
        }
        return;
      }

      // Confirm purchase
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Купить аватар?'),
          content: Text('Стоимость: $_avatarUnlockCost золота'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Отмена')),
            ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Купить')),
          ],
        ),
      );
      if (ok != true || !mounted) return;

      // Deduct gold
      economy['gold'] = gold - _avatarUnlockCost;
      snap['economy'] = economy;

      // Add to unlocked
      final cosmetics = (snap['cosmetics'] is Map)
          ? Map<String, dynamic>.from(snap['cosmetics'] as Map)
          : <String, dynamic>{};
      final unlockedList = List<String>.from(
          (cosmetics['unlockedAvatars'] is List) ? cosmetics['unlockedAvatars'] as List : []);
      unlockedList.add(avatarId);
      cosmetics['unlockedAvatars'] = unlockedList;
      snap['cosmetics'] = cosmetics;

      // Also equip it
      final char = (snap['character'] is Map)
          ? Map<String, dynamic>.from(snap['character'] as Map)
          : <String, dynamic>{};
      char['avatarId'] = avatarId;
      snap['character'] = char;

      await _store.writeSnapshot(snap);
      if (mounted) setState(() => _snapshot = snap);
    }
  }

  @override
  Widget build(BuildContext context) {
    // FIX #1: Block shop during quiz
    final currentAppState = ref.watch(appStateProvider);
    if (currentAppState == AppState.quizActive) {
      return Scaffold(
        backgroundColor: const Color(0xFF0E0F12),
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Магазин недоступен во время квиза',
                    style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Назад'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final args = _args ?? const ShopScreenArgs(initialTab: _ShopTab.energy, fromEnergyZero: false, focus: null);

    if (_loading || _snapshot == null) {
      return const Scaffold(
        backgroundColor: Color(0xFF0E0F12),
        body: SafeArea(child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      );
    }

    final snap = _snapshot!;
    final now = _nowMs();

    final economy = (snap['economy'] is Map) ? Map<String, dynamic>.from(snap['economy'] as Map) : <String, dynamic>{};
    final energyRaw = (snap['energy'] is Map) ? Map<String, dynamic>.from(snap['energy'] as Map) : <String, dynamic>{};

    final energy = _store.recomputeEnergy(energyRaw, now);
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final maxE = (energy['max'] as num?)?.toInt() ?? 10;
    final next = _store.nextEnergyIn(energy, now);

    final gold = (economy['gold'] as num?)?.toInt() ?? 0;
    final gems = (economy['gems'] as num?)?.toInt() ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFF0E0F12),
      body: SafeArea(
        child: Column(
          children: [
            _TopHeader(
              title: 'Магазин',
              onBack: () => Navigator.of(context).maybePop(),
              onSettings: () => Navigator.of(context).pushNamed('/settings'),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
              child: TabBar(
                controller: _tabController,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white60,
                indicatorColor: const Color(0xFFB9A6FF),
                tabs: const [
                  Tab(text: 'Энергия'),
                  Tab(text: 'Валюта'),
                  Tab(text: 'Косметика'),
                ],
              ),
            ),

            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  // ENERGY
                  ListView(
                    controller: _energyScroll,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    physics: const ClampingScrollPhysics(),
                    children: [
                      if (args.fromEnergyZero) ...[
                        const _Banner(text: 'Недостаточно энергии'),
                        const SizedBox(height: 12),
                      ],

                      _EnergyStatusCard(
                        energyText: '$cur/$maxE',
                        nextEnergyText: cur >= maxE ? 'Энергия полная' : 'через ${_fmtMmSs(next)}',
                        onFullRestore: _buyEnergyFullGems,
                        fullRestoreEnabled: cur < maxE,
                      ),

                      const SizedBox(height: 12),

                      _OfferCard(
                        key: _energyOfferKey,
                        title: '+1 энергия',
                        subtitle: 'Восстановить 1 энергию',
                        priceText: '${_Catalog.energyPlus1GoldPrice} gold',
                        disabled: cur >= maxE,
                        cooldownLeft: _cooldownLeft('energy_plus_1_gold'),
                        onBuy: _buyEnergyPlus1Gold,
                        highlight: args.fromEnergyZero,
                      ),

                      const SizedBox(height: 10),

                      _OfferCard(
                        title: 'Полная энергия',
                        subtitle: 'Восстановить до $maxE/$maxE',
                        priceText: '${_Catalog.energyFullGemsPrice} gems',
                        disabled: cur >= maxE,
                        cooldownLeft: _cooldownLeft('energy_full_gems'),
                        onBuy: _buyEnergyFullGems,
                        highlight: args.fromEnergyZero,
                      ),
                    ],
                  ),

                  // CURRENCY
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    physics: const ClampingScrollPhysics(),
                    children: [
                      _WalletRow(gold: gold, gems: gems),
                      const SizedBox(height: 12),
                      const _SectionTitle('Gems (IAP)'),
                      const _StubCard(text: 'Пакеты кристаллов (MVP заглушка)'),
                      const SizedBox(height: 12),
                      const _SectionTitle('Обмен'),
                      const _StubCard(text: 'Обмен gems → gold (MVP заглушка)'),
                      const SizedBox(height: 12),
                      _Pressable(
                        onTap: () => _snack('Restore purchases (TODO)'),
                        child: const _ActionButton(text: 'Восстановить покупки'),
                      ),
                    ],
                  ),

                  // COSMETICS
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    physics: const ClampingScrollPhysics(),
                    children: [
                      const _SectionTitle('Косметика'),
                      const SizedBox(height: 8),
                      Builder(builder: (_) {
                        final snap = _snapshot!;
                        final unlocked = _getUnlockedAvatars(snap);
                        final equipped = _getEquippedAvatar(snap);
                        final roles = <String, String>{
                          'explorer': 'Исследователь',
                          'scientist': 'Учёный',
                          'adventurer': 'Авантюрист',
                          'time_traveler': 'Путешественник во времени',
                        };
                        return Column(
                          children: roles.entries.map((e) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _AvatarsBlock(
                              title: e.value,
                              avatars: _avatarIdsForRole(e.key),
                              resolvePath: _avatarAssetPath,
                              unlockedAvatars: unlocked,
                              equippedAvatarId: equipped,
                              onTap: _onAvatarTap,
                            ),
                          )).toList(),
                        );
                      }),
                    ],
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

/// -------------------------
/// UI bits
/// -------------------------
class _TopHeader extends StatelessWidget {
  final String title;
  final VoidCallback onBack;
  final VoidCallback onSettings;

  const _TopHeader({
    required this.title,
    required this.onBack,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Row(
        children: [
          _Pressable(
            onTap: onBack,
            child: const _IconCapsule(
              child: Image(
                image: AssetImage('assets/ui/buttons/back.png'),
                width: 22,
                height: 22,
                fit: BoxFit.contain,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 22),
            ),
          ),
          _Pressable(
            onTap: onSettings,
            child: const _IconCapsule(child: Icon(Icons.settings, color: Colors.white70)),
          ),
        ],
      ),
    );
  }
}

class _IconCapsule extends StatelessWidget {
  final Widget child;
  const _IconCapsule({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: const Color(0xFF151822),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Center(child: child),
    );
  }
}

class _Banner extends StatelessWidget {
  final String text;
  const _Banner({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF1C2130),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Text(text, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w800)),
    );
  }
}

class _WalletRow extends StatelessWidget {
  final int gold;
  final int gems;

  const _WalletRow({required this.gold, required this.gems});

  @override
  Widget build(BuildContext context) {
    Widget pill(String t) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF151822),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0x22FFFFFF)),
          ),
          child: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
        );

    return Row(
      children: [
        Expanded(child: pill('Gold: $gold')),
        const SizedBox(width: 10),
        Expanded(child: pill('Gems: $gems')),
      ],
    );
  }
}

class _EnergyStatusCard extends StatelessWidget {
  final String energyText;
  final String nextEnergyText;
  final VoidCallback onFullRestore;
  final bool fullRestoreEnabled;

  const _EnergyStatusCard({
    required this.energyText,
    required this.nextEnergyText,
    required this.onFullRestore,
    required this.fullRestoreEnabled,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151822),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Энергия: $energyText', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text('Следующая энергия: $nextEnergyText', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          _Pressable(
            onTap: fullRestoreEnabled ? onFullRestore : null,
            child: _ActionButton(text: 'Полностью восстановить', disabled: !fullRestoreEnabled),
          ),
        ],
      ),
    );
  }
}

class _OfferCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String priceText;
  final bool disabled;
  final Duration cooldownLeft;
  final VoidCallback onBuy;
  final bool highlight;

  const _OfferCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.priceText,
    required this.disabled,
    required this.cooldownLeft,
    required this.onBuy,
    required this.highlight,
  });

  @override
  Widget build(BuildContext context) {
    final canBuy = !disabled && cooldownLeft == Duration.zero;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151822),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: highlight ? const Color(0x66B9A6FF) : const Color(0x22FFFFFF)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Text(subtitle, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(priceText, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                if (disabled) ...[
                  const SizedBox(height: 6),
                  const Text('Энергия полная', style: TextStyle(color: Colors.white54, fontWeight: FontWeight.w700)),
                ] else if (cooldownLeft > Duration.zero) ...[
                  const SizedBox(height: 6),
                  Text('Подождите ${cooldownLeft.inSeconds + 1}с', style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w700)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          _Pressable(
            onTap: canBuy ? onBuy : null,
            child: _ActionButton(text: 'Купить', disabled: !canBuy),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w900)),
    );
  }
}

class _AvatarsBlock extends StatelessWidget {
  final String title;
  final List<String> avatars;
  final String Function(String avatarId) resolvePath;
  final Set<String> unlockedAvatars;
  final String? equippedAvatarId;
  final void Function(String avatarId) onTap;

  const _AvatarsBlock({
    required this.title,
    required this.avatars,
    required this.resolvePath,
    required this.unlockedAvatars,
    this.equippedAvatarId,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151822),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: avatars
                .map((id) => _AvatarTile(
                      assetPath: resolvePath(id),
                      unlocked: unlockedAvatars.contains(id),
                      equipped: equippedAvatarId == id,
                      onTap: () => onTap(id),
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }
}

class _AvatarTile extends StatelessWidget {
  final String assetPath;
  final bool unlocked;
  final bool equipped;
  final VoidCallback onTap;

  const _AvatarTile({
    required this.assetPath,
    required this.unlocked,
    required this.equipped,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: const Color(0xFF0F1320),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: equipped
                ? const Color(0xFFB9A6FF)
                : unlocked
                    ? const Color(0x44FFFFFF)
                    : const Color(0x22FFFFFF),
            width: equipped ? 2.5 : 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            children: [
              Image.asset(
                assetPath,
                fit: BoxFit.cover,
                width: 64,
                height: 64,
                errorBuilder: (_, __, ___) => const Center(
                  child: Icon(Icons.person, color: Colors.white70),
                ),
              ),
              // Locked overlay
              if (!unlocked)
                Container(
                  color: const Color(0xAA000000),
                  child: const Center(
                    child: Icon(Icons.lock, color: Colors.white54, size: 20),
                  ),
                ),
              // Equipped checkmark
              if (equipped)
                const Positioned(
                  right: 2,
                  bottom: 2,
                  child: CircleAvatar(
                    radius: 10,
                    backgroundColor: Color(0xFFB9A6FF),
                    child: Icon(Icons.check, color: Colors.white, size: 14),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StubCard extends StatelessWidget {
  final String text;
  const _StubCard({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF151822),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x22FFFFFF)),
      ),
      child: Text(text, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final String text;
  final bool disabled;

  const _ActionButton({required this.text, this.disabled = false});

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 120),
      opacity: disabled ? 0.45 : 1.0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: const LinearGradient(colors: [Color(0xFFB9A6FF), Color(0xFF7F5CFF)]),
          boxShadow: const [BoxShadow(blurRadius: 16, offset: Offset(0, 8), color: Color(0x22000000))],
        ),
        child: Text(text, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
      ),
    );
  }
}

/// press-state: scale 1.0→0.92, opacity 1.0→0.7
class _Pressable extends StatefulWidget {
  final VoidCallback? onTap;
  final Widget child;

  const _Pressable({required this.onTap, required this.child});

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 110),
        scale: _down ? 0.92 : 1.0,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 110),
          opacity: _down ? 0.7 : 1.0,
          child: widget.child,
        ),
      ),
    );
  }
}
