import 'package:flutter/material.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';

/// Modern dimmer-style illuminated ON/OFF switch with a glowing circular
/// indicator, smooth brightness interpolation, and clear active/inactive state.
class DimmerToggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final String activeLabel;
  final String inactiveLabel;
  final Color activeColor;

  const DimmerToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeLabel = 'روشن',
    this.inactiveLabel = 'خاموش',
    this.activeColor = AppColors.primary,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: value,
      label: value ? activeLabel : inactiveLabel,
      child: GestureDetector(
        onTap: () => onChanged(!value),
        behavior: HitTestBehavior.opaque,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(
            begin: value ? 1.0 : 0.0,
            end: value ? 1.0 : 0.0,
          ),
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          builder: (context, brightness, _) {
            final glowColor = Color.lerp(
              Colors.transparent,
              activeColor.withValues(alpha: 0.45),
              brightness,
            )!;
            final ringBorderColor = Color.lerp(
              AppColors.border,
              activeColor,
              brightness,
            )!;
            final coreColor = Color.lerp(
              AppColors.surfaceLight,
              activeColor,
              brightness,
            )!;
            final pillBackground = Color.lerp(
              AppColors.surfaceElevated,
              activeColor.withValues(alpha: 0.16),
              brightness,
            )!;

            return AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: pillBackground,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: ringBorderColor.withValues(alpha: value ? 0.8 : 0.5),
                  width: 1.2,
                ),
                boxShadow: value
                    ? [
                        BoxShadow(
                          color: glowColor,
                          blurRadius: 16,
                          spreadRadius: 1,
                        ),
                      ]
                    : const [],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Circular illuminated dimmer indicator
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: value
                            ? [
                                Colors.white.withValues(alpha: 0.92),
                                coreColor,
                                activeColor.withValues(alpha: 0.6),
                              ]
                            : [AppColors.surfaceLight, AppColors.surface],
                      ),
                      border: Border.all(
                        color: value
                            ? Colors.white.withValues(alpha: 0.7)
                            : AppColors.textMuted.withValues(alpha: 0.4),
                        width: 1.5,
                      ),
                      boxShadow: value
                          ? [
                              BoxShadow(
                                color: activeColor.withValues(alpha: 0.75),
                                blurRadius: 10,
                                spreadRadius: 1,
                              ),
                            ]
                          : const [],
                    ),
                    child: Center(
                      child: Icon(
                        Icons.power_settings_new_rounded,
                        size: 13,
                        color: value ? Colors.black : AppColors.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 220),
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w700,
                      color: value ? activeColor : AppColors.textSecondary,
                    ),
                    child: Text(value ? activeLabel : inactiveLabel),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
