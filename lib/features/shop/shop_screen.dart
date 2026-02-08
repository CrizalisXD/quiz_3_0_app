import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quiz_3_0_app/core/storage_keys.dart';
class ShopScreen extends StatefulWidget {
  static const routeName = '/shop';

  const ShopScreen({super.key});

  @override
  State<ShopScreen> createState() => _ShopScreenState();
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

  Map<String, dynamic> recomputeEnergy(Map<String, dynamic> energy, int nowMs) {
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final max = (energy['max'] as num?)?.toInt() ?? 10;
    final regenRateSec = (energy['regenRateSec'] as num?)?.toInt() ?? 1200;
    final lastUpdateAt = (energy['lastUpdateAt'] as num?)?.toInt() ?? nowMs;

    if (cur >= max) {
      // держим время свежим, чтобы не уходить в минус
      return {'current': max, 'max': max, 'regenRateSec': regenRateSec, 'lastUpdateAt': nowMs};
    }

    final elapsedSec = ((nowMs - lastUpdateAt) / 1000).floor();
    if (elapsedSec <= 0) {
      return {'current': cur, 'max': max, 'regenRateSec': regenRateSec, 'lastUpdateAt': lastUpdateAt};
    }

    final gained = elapsedSec ~/ regenRateSec;
    if (gained <= 0) {
      return {'current': cur, 'max': max, 'regenRateSec': regenRateSec, 'lastUpdateAt': lastUpdateAt};
    }

    final newCur = (cur + gained).clamp(0, max);
    final remainderSec = elapsedSec % regenRateSec;
    final newLast = nowMs - remainderSec * 1000;

    return {'current': newCur, 'max': max, 'regenRateSec': regenRateSec, 'lastUpdateAt': newLast};
  }

  Duration nextEnergyIn(Map<String, dynamic> energy, int nowMs) {
    final cur = (energy['current'] as num?)?.toInt() ?? 0;
    final max = (energy['max'] as num?)?.toInt() ?? 10;
    final regenRateSec = (energy['regenRateSec'] as num?)?.toInt() ?? 1200;
    final lastUpdateAt = (energy['lastUpdateAt'] as num?)?.toInt() ?? nowMs;
    if (cur >= max) return Duration.zero;

    final elapsedSec = ((nowMs - lastUpdateAt) / 1000).floor();
    final mod = elapsedSec % regenRateSec;
    final left = (regenRateSec - mod).clamp(0, regenRateSec);
    return Duration(seconds: left);
  }
}

/// -------------------------
/// Shop catalog (MVP fixed)
/// -------------------------
class _Catalog {
  static const int energyPlus1GoldPrice = 500;
  static const int energyFullGemsPrice = 10;
  static const Duration cooldown = Duration(seconds: 3);
}

class _ShopScreenState extends State<ShopScreen> with SingleTickerProviderStateMixin {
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

  @override
  Widget build(BuildContext context) {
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
                    children: const [
                      _SectionTitle('Косметика'),
                      _StubCard(text: 'Скоро'),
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
