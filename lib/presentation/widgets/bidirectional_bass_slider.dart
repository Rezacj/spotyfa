import 'package:flutter/material.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';

/// Bidirectional bass slider supporting negative cut (-12 dB), neutral zero (0 dB),
/// and positive boost (+12 dB) with the active track originating from center zero.
class BidirectionalBassSlider extends StatelessWidget {
  final double valueDb;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final double minDb;
  final double maxDb;

  const BidirectionalBassSlider({
    super.key,
    required this.valueDb,
    required this.enabled,
    required this.onChanged,
    this.minDb = -12.0,
    this.maxDb = 12.0,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = valueDb.clamp(minDb, maxDb);

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          SizedBox(
            height: 44,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final trackWidth = constraints.maxWidth - 28;
                const horizontalPad = 14.0;
                final centerX = horizontalPad + trackWidth / 2;
                final normalized = (clamped - minDb) / (maxDb - minDb);
                final thumbX = horizontalPad + normalized * trackWidth;
                final activeStart = thumbX < centerX ? thumbX : centerX;
                final activeWidth = (thumbX - centerX).abs();

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: enabled
                      ? (details) => _handleDrag(
                          details.localPosition.dx,
                          horizontalPad,
                          trackWidth,
                        )
                      : null,
                  onTapDown: enabled
                      ? (details) => _handleDrag(
                          details.localPosition.dx,
                          horizontalPad,
                          trackWidth,
                        )
                      : null,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      // Full inactive track
                      Positioned(
                        left: horizontalPad,
                        right: horizontalPad,
                        child: Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      // Center neutral 0 dB tick mark
                      Positioned(
                        left: centerX - 1,
                        child: Container(
                          width: 2,
                          height: 16,
                          decoration: BoxDecoration(
                            color: enabled
                                ? Colors.white70
                                : AppColors.textMuted.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                      ),
                      // Active bar originating from 0 dB center
                      Positioned(
                        left: activeStart,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 80),
                          width: activeWidth,
                          height: 6,
                          decoration: BoxDecoration(
                            color: enabled
                                ? (clamped >= 0
                                      ? AppColors.primary
                                      : const Color(0xFF38BDF8))
                                : AppColors.textMuted.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      // Thumb
                      Positioned(
                        left: thumbX - 11,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: enabled
                                ? Colors.white
                                : AppColors.surfaceLight,
                            border: Border.all(
                              color: enabled
                                  ? (clamped >= 0
                                        ? AppColors.primary
                                        : const Color(0xFF38BDF8))
                                  : AppColors.textMuted,
                              width: 2.5,
                            ),
                            boxShadow: enabled
                                ? [
                                    BoxShadow(
                                      color:
                                          (clamped >= 0
                                                  ? AppColors.primary
                                                  : const Color(0xFF38BDF8))
                                              .withValues(alpha: 0.45),
                                      blurRadius: 10,
                                    ),
                                  ]
                                : const [],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${minDb.toInt()} dB', style: AppTextStyles.caption),
                GestureDetector(
                  onTap: enabled ? () => onChanged(0.0) : null,
                  child: Text(
                    '0 dB',
                    style: AppTextStyles.caption.copyWith(
                      color: clamped.abs() < 0.25 && enabled
                          ? AppColors.primary
                          : AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text('+${maxDb.toInt()} dB', style: AppTextStyles.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _handleDrag(double localDx, double pad, double trackWidth) {
    final ratio = ((localDx - pad) / trackWidth).clamp(0.0, 1.0);
    var next = minDb + ratio * (maxDb - minDb);
    // Gentle center detent near 0 dB for accurate neutral reset
    if (next.abs() < 0.45) {
      next = 0.0;
    } else {
      next = (next * 2).round() / 2.0;
    }
    onChanged(next.clamp(minDb, maxDb));
  }
}
