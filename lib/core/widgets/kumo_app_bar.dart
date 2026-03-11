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
    final showBack = onBack != null;

    return AppBar(
      elevation: 0,
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      toolbarHeight: toolbarH,
      leadingWidth: showBack ? backButtonSize + 24 : 0,
      leading: showBack
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onBack,
              child: Center(
                child: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: textColor,
                  size: backButtonSize * 0.65,
                ),
              ),
            )
          : null,
      automaticallyImplyLeading: false,
      title: Text(
        title,
        style: TextStyle(
          color: textColor,
          fontWeight: FontWeight.w900,
          fontSize: 20,
        ),
      ),
      centerTitle: true,
      actions: trailing != null
          ? [
              const SizedBox(width: 6),
              trailing!,
              const SizedBox(width: 8),
            ]
          : null,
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
