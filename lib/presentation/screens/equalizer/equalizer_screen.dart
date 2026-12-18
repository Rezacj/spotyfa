import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/constants/app_constants.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/widgets/bidirectional_bass_slider.dart';
import 'package:spotyfa/presentation/widgets/dimmer_toggle.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class EqualizerScreen extends ConsumerWidget {
  const EqualizerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final isEn = settings.localeCode == 'en';
    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;

    final bassCard = _buildBassCard(
      isEn: isEn,
      compact: compact,
      enabled: settings.bassEnabled,
      bassLevel: settings.bassLevel,
      onToggle: notifier.setBassEnabled,
      onLevelChanged: notifier.setBassLevel,
    );

    final vocalCard = _buildVocalClarityCard(
      isEn: isEn,
      compact: compact,
      enabled: settings.vocalClarityEnabled,
      level: settings.vocalClarityLevel,
      onToggle: notifier.setVocalClarityEnabled,
      onLevelChanged: notifier.setVocalClarityLevel,
    );

    final eqCard = GlassContainer(
      padding: EdgeInsets.all(compact ? 12 : 16),
      borderRadius: BorderRadius.circular(20),
      solidColor: AppColors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEn ? '5-Band Equalizer' : 'اکولایزر ۵ بانده',
                      style: AppTextStyles.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isEn
                          ? 'Adjust frequency balance'
                          : 'تنظیم دقیق باندهای فرکانسی صدا',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              DimmerToggle(
                value: settings.eqEnabled,
                onChanged: notifier.setEqEnabled,
                activeLabel: isEn ? 'ON' : 'روشن',
                inactiveLabel: isEn ? 'OFF' : 'خاموش',
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Presets
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AppConstants.equalizerPresets.map((preset) {
              final isSelected =
                  settings.eqEnabled && settings.eqPreset == preset.id;
              return GestureDetector(
                onTap: () => notifier.applyEqPreset(preset.id),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? AppColors.primary
                        : AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected ? AppColors.primary : AppColors.border,
                    ),
                  ),
                  child: Text(
                    isEn ? preset.titleEn : preset.titleFa,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: isSelected
                          ? Colors.black
                          : AppColors.textSecondary,
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 18),

          // Vertical Band Sliders (kept LTR for frequency order 60Hz -> 14kHz)
          Directionality(
            textDirection: TextDirection.ltr,
            child: GlassContainer(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 4 : 8,
                vertical: 14,
              ),
              solidColor: AppColors.background,
              glassOpacity: 0.45,
              borderRadius: BorderRadius.circular(16),
              borderColor: AppColors.divider,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('+12 dB', style: AppTextStyles.caption),
                        Text(
                          '0 dB',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Text('-12 dB', style: AppTextStyles.caption),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: List.generate(5, (idx) {
                      final gain = idx < settings.eqBands.length
                          ? settings.eqBands[idx]
                          : 0.0;
                      final formattedGain = gain > 0
                          ? '+${gain.toStringAsFixed(0)}'
                          : gain.toStringAsFixed(0);
                      return Expanded(
                        child: Column(
                          children: [
                            Text(
                              compact ? formattedGain : '$formattedGain dB',
                              style: AppTextStyles.caption.copyWith(
                                color: settings.eqEnabled
                                    ? AppColors.textPrimary
                                    : AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            SizedBox(
                              height: compact ? 128 : 148,
                              child: RotatedBox(
                                quarterTurns: 3,
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 4,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 7,
                                    ),
                                    activeTrackColor: settings.eqEnabled
                                        ? AppColors.primary
                                        : AppColors.textMuted,
                                    thumbColor: settings.eqEnabled
                                        ? Colors.white
                                        : AppColors.textSecondary,
                                  ),
                                  child: Slider(
                                    value: gain.clamp(-12.0, 12.0),
                                    min: -12.0,
                                    max: 12.0,
                                    divisions: 24,
                                    onChanged: settings.eqEnabled
                                        ? (val) =>
                                              notifier.setEqBandGain(idx, val)
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              AppConstants.eqBandLabels[idx],
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: compact ? 9 : 10,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          isEn ? 'Audio Equalizer' : 'اکولایزر و تنظیم صدا',
          style: AppTextStyles.titleLarge,
        ),
        actions: [
          TextButton.icon(
            onPressed: () => notifier.resetEqualizer(),
            icon: const Icon(
              Icons.restart_alt_rounded,
              size: 18,
              color: AppColors.textSecondary,
            ),
            label: Text(
              isEn ? 'Reset' : 'بازنشانی',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: responsive.isDesktop ? 980 : 680,
            ),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                responsive.horizontalPadding,
                8,
                responsive.horizontalPadding,
                32,
              ),
              children: [
                if (responsive.width >= 820)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: bassCard),
                      const SizedBox(width: 14),
                      Expanded(child: vocalCard),
                    ],
                  )
                else ...[
                  bassCard,
                  const SizedBox(height: 14),
                  vocalCard,
                ],
                const SizedBox(height: 14),
                eqCard,
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBassCard({
    required bool isEn,
    required bool compact,
    required bool enabled,
    required double bassLevel,
    required ValueChanged<bool> onToggle,
    required ValueChanged<double> onLevelChanged,
  }) {
    final signLabel = bassLevel > 0
        ? '+${bassLevel.toStringAsFixed(1)} dB'
        : '${bassLevel.toStringAsFixed(1)} dB';

    return GlassContainer(
      padding: EdgeInsets.all(compact ? 12 : 16),
      solidColor: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      borderColor: enabled
          ? AppColors.primary.withValues(alpha: 0.45)
          : AppColors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.speaker_rounded,
                          size: 20,
                          color: enabled
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            isEn ? 'Bass Adjustment' : 'تنظیم باس',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isEn
                          ? 'Increase or reduce low-frequency punch'
                          : 'افزایش یا کاهش فرکانس‌های بم موسیقی',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              DimmerToggle(
                value: enabled,
                onChanged: onToggle,
                activeLabel: isEn ? 'ON' : 'روشن',
                inactiveLabel: isEn ? 'OFF' : 'خاموش',
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isEn ? 'Intensity' : 'میزان باس',
                style: AppTextStyles.bodySmall,
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    signLabel,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: enabled
                          ? (bassLevel >= 0
                                ? AppColors.primary
                                : const Color(0xFF38BDF8))
                          : AppColors.textMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          BidirectionalBassSlider(
            valueDb: bassLevel,
            enabled: enabled,
            onChanged: onLevelChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildVocalClarityCard({
    required bool isEn,
    required bool compact,
    required bool enabled,
    required double level,
    required ValueChanged<bool> onToggle,
    required ValueChanged<double> onLevelChanged,
  }) {
    final pct = (level * 100).round();
    const vocalAccent = Color(0xFF22C55E);

    return GlassContainer(
      padding: EdgeInsets.all(compact ? 12 : 16),
      solidColor: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      borderColor: enabled
          ? vocalAccent.withValues(alpha: 0.45)
          : AppColors.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.mic_rounded,
                          size: 20,
                          color: enabled
                              ? vocalAccent
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            isEn ? 'Vocal Clarity' : 'شفاف‌سازی صدای خواننده',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isEn
                          ? 'Highlights vocals clearly over instruments'
                          : 'تفکیک و وضوح بیشتر صدای خواننده در موسیقی',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              DimmerToggle(
                value: enabled,
                onChanged: onToggle,
                activeLabel: isEn ? 'ON' : 'روشن',
                inactiveLabel: isEn ? 'OFF' : 'خاموش',
                activeColor: vocalAccent,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isEn ? 'Clarity Level' : 'سطح شفافیت صدا',
                style: AppTextStyles.bodySmall,
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$pct%',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: enabled ? vocalAccent : AppColors.textMuted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Directionality(
            textDirection: TextDirection.ltr,
            child: SliderTheme(
              data: SliderThemeData(
                activeTrackColor: enabled
                    ? vocalAccent
                    : AppColors.textMuted.withValues(alpha: 0.4),
                inactiveTrackColor: AppColors.surfaceLight,
                thumbColor: enabled ? Colors.white : AppColors.surfaceLight,
                trackHeight: 5,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              ),
              child: Slider(
                value: level.clamp(0.0, 1.0),
                min: 0.0,
                max: 1.0,
                divisions: 20,
                onChanged: enabled ? onLevelChanged : null,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              _clarityQuickButton(
                label: isEn ? 'Soft' : 'ملایم',
                selected: enabled && level <= 0.4,
                enabled: enabled,
                onTap: () => onLevelChanged(0.35),
              ),
              _clarityQuickButton(
                label: isEn ? 'Balanced' : 'متعادل',
                selected: enabled && level > 0.4 && level < 0.8,
                enabled: enabled,
                onTap: () => onLevelChanged(0.65),
              ),
              _clarityQuickButton(
                label: isEn ? 'Clear' : 'حداکثر',
                selected: enabled && level >= 0.8,
                enabled: enabled,
                onTap: () => onLevelChanged(0.95),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _clarityQuickButton({
    required String label,
    required bool selected,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.18)
              : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: !enabled
                ? AppColors.textMuted
                : (selected ? AppColors.primary : AppColors.textSecondary),
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
