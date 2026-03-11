import 'dart:math' as math;

import 'package:flutter/material.dart';

class RewardFlightOverlay extends StatefulWidget {
  final Offset goldSource;
  final Offset xpSource;
  final Offset goldTarget;
  final Offset xpTarget;
  final Offset xpBarTarget;
  final int rewardXp;
  final VoidCallback onDone;

  const RewardFlightOverlay({
    super.key,
    required this.goldSource,
    required this.xpSource,
    required this.goldTarget,
    required this.xpTarget,
    required this.xpBarTarget,
    required this.rewardXp,
    required this.onDone,
  });

  @override
  State<RewardFlightOverlay> createState() => _RewardFlightOverlayState();
}

class _RewardFlightOverlayState extends State<RewardFlightOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _gold = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 760));
  late final AnimationController _xp = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 820));

  @override
  void initState() {
    super.initState();
    _gold.forward();
    _xp.forward();
    Future<void>.delayed(const Duration(milliseconds: 920), widget.onDone);
  }

  @override
  void dispose() {
    _gold.dispose();
    _xp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([_gold, _xp]),
      builder: (_, __) {
        final children = <Widget>[
          ..._buildGoldParticles(_gold.value),
          ..._buildXpParticles(_xp.value),
          ..._buildXpBarParticles(_xp.value),
          ..._buildXpBarGlow(_xp.value, widget.rewardXp),
        ];

        return Stack(children: children);
      },
    );
  }

  List<Widget> _buildGoldParticles(double t) {
    return _buildParticles(
      count: 10,
      t: t,
      source: widget.goldSource,
      target: widget.goldTarget,
      assetPath: 'assets/fx/coin.png',
      trailAssetPath: 'assets/fx/coin_trail.png',
      fallbackIcon: Icons.monetization_on,
      tint: const Color(0xFFFFD66B),
    );
  }

  List<Widget> _buildXpParticles(double t) {
    return _buildParticles(
      count: 6,
      t: t,
      source: widget.xpSource,
      target: widget.xpTarget,
      assetPath: 'assets/fx/xp_orb.png',
      fallbackIcon: Icons.auto_awesome,
      tint: const Color(0xFF9BD4FF),
    );
  }

  List<Widget> _buildXpBarParticles(double t) {
    return _buildParticles(
      count: 4,
      t: (t - 0.15).clamp(0.0, 1.0),
      source: widget.xpSource + const Offset(0, -10),
      target: widget.xpBarTarget,
      assetPath: 'assets/fx/spark.png',
      fallbackIcon: Icons.circle,
      tint: const Color(0xFF9BD4FF),
      size: 10,
    );
  }

  List<Widget> _buildXpBarGlow(double t, int rewardXp) {
    if (t < 0.6) return const <Widget>[];
    final strength = (rewardXp / 220.0).clamp(0.35, 1.6);
    final p = ((t - 0.6) / 0.4).clamp(0.0, 1.0);
    final alpha = ((1 - p).clamp(0.0, 1.0) * 0.65 * strength).clamp(0.0, 1.0);
    final scale = 0.88 + (0.24 * p) + (0.06 * (strength - 1.0));
    final glowWidth = 104.0 + 26.0 * strength;
    final glowHeight = 24.0 + 6.0 * strength;
    return <Widget>[
      Positioned(
        left: widget.xpBarTarget.dx - glowWidth / 2,
        top: widget.xpBarTarget.dy - glowHeight / 2,
        child: Opacity(
          opacity: alpha,
          child: Transform.scale(
            scale: scale,
            child: Image.asset(
              'assets/fx/xp_glow.png',
              width: glowWidth,
              height: glowHeight,
              fit: BoxFit.fill,
              errorBuilder: (_, __, ___) => Container(
                width: glowWidth,
                height: glowHeight,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(
                    colors: [Color(0x559BD4FF), Color(0x119BD4FF)],
                  ),
                ),
              ),
            ),
          ),
        ),
      )
    ];
  }

  List<Widget> _buildParticles({
    required int count,
    required double t,
    required Offset source,
    required Offset target,
    required String assetPath,
    String? trailAssetPath,
    required IconData fallbackIcon,
    required Color tint,
    double size = 14,
  }) {
    if (t <= 0) return const <Widget>[];
    final eased = Curves.easeOutCubic.transform(t.clamp(0.0, 1.0));

    return List<Widget>.generate(count, (i) {
      final stagger = (i * 0.055).clamp(0.0, 0.55);
      final localT = ((eased - stagger) / (1 - stagger)).clamp(0.0, 1.0);
      if (localT <= 0) return const SizedBox.shrink();

      final spread = (i - count / 2) * 4.0;
      final p0 = source + Offset(spread, (i % 3 - 1) * 6.0);
      final ctrl = Offset(
        (source.dx + target.dx) * 0.5,
        source.dy - 42 - (i % 4) * 5.0,
      );
      final p = _bezier(p0, ctrl, target, localT);
      final pPrev = _bezier(p0, ctrl, target, (localT - 0.06).clamp(0.0, 1.0));
      final direction = p - pPrev;
      final angle = math.atan2(direction.dy, direction.dx);

      final alpha = (1 - localT).clamp(0.0, 1.0);
      final scale =
          (0.85 + 0.25 * math.sin(localT * math.pi)) * (1 - 0.15 * localT);

      return Positioned(
        left: p.dx - size / 2,
        top: p.dy - size / 2,
        child: Opacity(
          opacity: alpha,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (trailAssetPath != null)
                Positioned(
                  left: -size * 1.2,
                  top: -size * 0.35,
                  child: Opacity(
                    opacity: alpha * 0.55,
                    child: Transform.rotate(
                      angle: angle,
                      child: Image.asset(
                        trailAssetPath,
                        width: size * 2.0,
                        height: size * 1.0,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              Transform.scale(
                scale: scale,
                child: _FxSprite(
                  assetPath: assetPath,
                  fallbackIcon: fallbackIcon,
                  tint: tint,
                  size: size,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Offset _bezier(Offset p0, Offset p1, Offset p2, double t) {
    final a = Offset.lerp(p0, p1, t)!;
    final b = Offset.lerp(p1, p2, t)!;
    return Offset.lerp(a, b, t)!;
  }
}

class _FxSprite extends StatelessWidget {
  final String assetPath;
  final IconData fallbackIcon;
  final Color tint;
  final double size;

  const _FxSprite({
    required this.assetPath,
    required this.fallbackIcon,
    required this.tint,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => Icon(fallbackIcon, color: tint, size: size),
    );
  }
}
