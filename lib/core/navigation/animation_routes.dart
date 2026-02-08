import 'package:flutter/material.dart';

class AnimationRoutes {
  static const Duration transitionDuration = Duration(milliseconds: 500);
  static const Duration fadeDuration = Duration(milliseconds: 240);
  static const Duration fadeSlideDuration = Duration(milliseconds: 280);
  static const Duration fadeSlideReverseDuration = Duration(milliseconds: 240);

  static PageRouteBuilder<T> cardToTopArea<T>({
    required Widget page,
    RouteSettings? settings,
  }) {
    return PageRouteBuilder<T>(
      settings: settings,
      transitionDuration: transitionDuration,
      reverseTransitionDuration: transitionDuration,
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, animation, __, child) {
        final curve = CurvedAnimation(
          parent: animation,
          curve: Curves.easeInOutCubic,
          reverseCurve: Curves.easeInOutCubic,
        );
        final t = curve.value;
        final isReverse = animation.status == AnimationStatus.reverse;
        final translateY = (isReverse ? -1 : 1) * (1.0 - t) * 40.0;
        final scale = isReverse ? (1.0 + (1.0 - t) * 0.03) : (0.98 + (0.02 * t));
        final radius = 24.0 * (1.0 - t);
        final opacity = t.clamp(0.0, 1.0);

        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, translateY),
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.topCenter,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }

  static PageRouteBuilder<T> levelToQuiz<T>({
    required Widget page,
    RouteSettings? settings,
  }) {
    return PageRouteBuilder<T>(
      settings: settings,
      transitionDuration: transitionDuration,
      reverseTransitionDuration: transitionDuration,
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, animation, __, child) {
        final curve = CurvedAnimation(parent: animation, curve: Curves.easeInOutCubic);
        final t = curve.value;
        final scale = 0.98 + (0.02 * t);
        final opacity = t.clamp(0.0, 1.0);

        return Opacity(
          opacity: opacity,
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.center,
            child: child,
          ),
        );
      },
    );
  }

  static PageRouteBuilder<T> fade<T>({
    required Widget page,
    RouteSettings? settings,
    Duration duration = fadeDuration,
  }) {
    return PageRouteBuilder<T>(
      settings: settings,
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, animation, __, child) {
        final curve = CurvedAnimation(parent: animation, curve: Curves.easeInOut);
        return FadeTransition(opacity: curve, child: child);
      },
    );
  }

  static PageRouteBuilder<T> fadeSlide<T>({
    required Widget page,
    RouteSettings? settings,
  }) {
    return PageRouteBuilder<T>(
      settings: settings,
      transitionDuration: fadeSlideDuration,
      reverseTransitionDuration: fadeSlideReverseDuration,
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, animation, __, child) {
        final curve = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curve,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0.06, 0), end: Offset.zero).animate(curve),
            child: child,
          ),
        );
      },
    );
  }
}
