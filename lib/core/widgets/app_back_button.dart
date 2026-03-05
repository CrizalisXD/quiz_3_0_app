import 'package:flutter/material.dart';

class AppBackButton extends StatelessWidget {
  final VoidCallback onTap;
  final double iconSize;
  final double hitSize;

  const AppBackButton({
    super.key,
    required this.onTap,
    this.iconSize = 30,
    this.hitSize = 52,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(hitSize / 2),
      child: SizedBox(
        width: hitSize,
        height: hitSize,
        child: Center(
          child: Icon(
            Icons.arrow_back_ios_new_rounded,
            size: iconSize * 0.8,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
