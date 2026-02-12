// Consistent AppBar used across all non-Home screens.
// Matches the Achievements screen style: back button + centered title + optional trailing.

import 'dart:math' as math;

import 'package:flutter/material.dart';

class KumoAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final VoidCallback? onBack;
  final Widget? trailing;
  final bool lightTheme;

  /// Size of the back button image in logical pixels. Default = 32.
  final double backButtonSize;

  const KumoAppBar({
    super.key,
    required this.title,
    this.onBack,
    this.trailing,
    this.lightTheme = false,
    this.backButtonSize = 32,
  });

  @override
  Size get preferredSize {
    // Ensure toolbar can fit the back button + some padding
    final h = math.max(kToolbarHeight, backButtonSize + 16);
    return Size.fromHeight(h + 1); // +1 for bottom divider
  }

  @override
  Widget build(BuildContext context) {
    final textColor = lightTheme ? Colors.black : Colors.white;
    final toolbarH = math.max(kToolbarHeight, backButtonSize + 16);

    return AppBar(
      elevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: toolbarH,
      leadingWidth: backButtonSize + 24,
      leading: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onBack ?? () => Navigator.of(context).maybePop(),
        child: Center(
          child: Image.asset(
            'assets/ui/buttons/back.png',
            width: backButtonSize,
            height: backButtonSize,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Icon(
              Icons.arrow_back,
              color: textColor,
              size: backButtonSize * 0.6,
            ),
          ),
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: textColor,
          fontWeight: FontWeight.w900,
          fontSize: 20,
        ),
      ),
      centerTitle: true,
      actions: trailing != null ? [trailing!] : null,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Container(
          height: 1,
          color: lightTheme ? const Color(0x11000000) : const Color(0x22FFFFFF),
        ),
      ),
    );
  }
}
