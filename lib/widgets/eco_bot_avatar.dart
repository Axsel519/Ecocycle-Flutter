import 'package:flutter/material.dart';

import '../core/app_colors.dart';

class EcoBotAvatar extends StatelessWidget {
  final double size;
  final bool showOnlineIndicator;

  const EcoBotAvatar({
    super.key,
    this.size = 44,
    this.showOnlineIndicator = true,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            padding: EdgeInsets.all(size * 0.055),
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.primary, width: size * 0.055),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.16),
                  blurRadius: size * 0.16,
                  offset: Offset(0, size * 0.035),
                ),
              ],
            ),
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFFE5F8EE),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFF9EDAB9)),
              ),
              child: Icon(
                Icons.smart_toy_rounded,
                size: size * 0.54,
                color: AppColors.primaryDark,
              ),
            ),
          ),
          if (showOnlineIndicator)
            Positioned(
              right: size * 0.015,
              bottom: size * 0.035,
              child: Container(
                width: size * 0.23,
                height: size * 0.23,
                decoration: BoxDecoration(
                  color: const Color(0xFF48BE78),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: size * 0.045),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
