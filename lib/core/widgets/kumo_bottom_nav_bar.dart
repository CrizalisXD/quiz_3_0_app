import 'package:flutter/material.dart';

class KumoBottomNavBar extends StatefulWidget {
  final int currentIndex; // 0:home, 1:achievements, 2:profile, 3:shop
  final ValueChanged<int> onTap;

  const KumoBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  State<KumoBottomNavBar> createState() => _KumoBottomNavBarState();
}

class _KumoBottomNavBarState extends State<KumoBottomNavBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _anim;
  double _from = 0;
  double _to = 0;

  static const _labels = <String>[
    'Главная',
    'Достижения',
    'Профиль',
    'Магазин'
  ];
  static const _icons = <IconData>[
    Icons.home_rounded,
    Icons.emoji_events_rounded,
    Icons.person_rounded,
    Icons.storefront_rounded,
  ];

  @override
  void initState() {
    super.initState();
    _from = widget.currentIndex.toDouble();
    _to = widget.currentIndex.toDouble();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _anim = AlwaysStoppedAnimation<double>(_to);
  }

  @override
  void didUpdateWidget(covariant KumoBottomNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex == widget.currentIndex) return;
    _from = _anim.value;
    _to = widget.currentIndex.toDouble();
    _anim = Tween<double>(begin: _from, end: _to).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _controller
      ..reset()
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const horizontalInset = 10.0;
    return SizedBox(
      height: 92,
      child: LayoutBuilder(
        builder: (context, c) {
          final width = c.maxWidth;
          final contentWidth = width - horizontalInset * 2;
          final itemWidth = contentWidth / 4.0;
          return AnimatedBuilder(
            animation: _anim,
            builder: (context, _) {
              final activeCenterX =
                  horizontalInset + (itemWidth * _anim.value) + itemWidth / 2;
              return Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _BottomNavPainter(activeCenterX: activeCenterX),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                    child: Row(
                      children: List.generate(4, (i) {
                        return Expanded(
                          child: _NavItem(
                            label: _labels[i],
                            icon: _icons[i],
                            active: i == widget.currentIndex,
                            onTap: () => widget.onTap(i),
                          ),
                        );
                      }),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _NavItem({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 110),
        scale: _pressed ? 0.94 : 1.0,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 110),
          opacity: _pressed ? 0.72 : 1.0,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSlide(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                offset: Offset(0, active ? -0.18 : 0),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  width: active ? 42 : 26,
                  height: active ? 42 : 26,
                  decoration: BoxDecoration(
                    color: active ? Colors.white : Colors.transparent,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    widget.icon,
                    color: active ? const Color(0xFF111522) : Colors.white70,
                    size: active ? 22 : 20,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.label,
                style: TextStyle(
                  color: active ? Colors.white : Colors.white70,
                  fontWeight: FontWeight.w800,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNavPainter extends CustomPainter {
  final double activeCenterX;

  _BottomNavPainter({required this.activeCenterX});

  @override
  void paint(Canvas canvas, Size size) {
    const left = 0.0;
    const top = 8.0;
    final right = size.width;
    final bottom = size.height;
    const radius = 32.0;

    // Smooth notch: bezier dip, not circle subtraction.
    const notchHalfWidth = 48.0;
    const notchDepth = 14.0;

    final cx = activeCenterX.clamp(
      left + radius + notchHalfWidth,
      right - radius - notchHalfWidth,
    );

    final path = Path()
      ..moveTo(left + radius, top)
      ..lineTo(cx - notchHalfWidth, top)
      ..cubicTo(
        cx - notchHalfWidth * 0.60,
        top,
        cx - notchHalfWidth * 0.40,
        top + notchDepth,
        cx,
        top + notchDepth,
      )
      ..cubicTo(
        cx + notchHalfWidth * 0.40,
        top + notchDepth,
        cx + notchHalfWidth * 0.60,
        top,
        cx + notchHalfWidth,
        top,
      )
      ..lineTo(right - radius, top)
      ..quadraticBezierTo(right, top, right, top + radius)
      ..lineTo(right, bottom - radius)
      ..quadraticBezierTo(right, bottom, right - radius, bottom)
      ..lineTo(left + radius, bottom)
      ..quadraticBezierTo(left, bottom, left, bottom - radius)
      ..lineTo(left, top + radius)
      ..quadraticBezierTo(left, top, left + radius, top)
      ..close();

    canvas.drawShadow(path, const Color(0x99000000), 14, false);
    final fill = Paint()..color = const Color(0xFF111522);
    canvas.drawPath(path, fill);

    final stroke = Paint()
      ..color = const Color(0x22FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant _BottomNavPainter oldDelegate) {
    return (oldDelegate.activeCenterX - activeCenterX).abs() > 0.1;
  }
}
