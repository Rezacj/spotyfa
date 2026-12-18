import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/screens/equalizer/equalizer_screen.dart';

class AppHeader extends ConsumerWidget {
  final bool showBrand;

  const AppHeader({super.key, this.showBrand = true});

  static const String _logoSvg = '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M5 9.5C9.5 8 14.5 8.3 18.5 10.5" stroke="black" stroke-width="2.2" stroke-linecap="round"/>
  <path d="M6.5 13C10.2 11.8 14.2 12 17.3 13.8" stroke="black" stroke-width="1.9" stroke-linecap="round"/>
  <path d="M8 16.2C10.8 15.3 13.8 15.5 16 16.8" stroke="black" stroke-width="1.7" stroke-linecap="round"/>
</svg>
''';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final glassEnabled = ref.watch(
      settingsProvider.select((s) => s.glassEffectEnabled),
    );
    final userName = ref.watch(settingsProvider.select((s) => s.userName));
    final dspActive = ref.watch(
      settingsProvider.select((s) => s.bassEnabled || s.vocalClarityEnabled),
    );

    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;

    final headerBar = Container(
      height: 60,
      padding: EdgeInsets.symmetric(horizontal: responsive.horizontalPadding),
      decoration: BoxDecoration(
        color: glassEnabled
            ? AppColors.surface.withValues(alpha: 0.68)
            : AppColors.background,
        border: Border(
          bottom: BorderSide(
            color: glassEnabled
                ? Colors.white.withValues(alpha: 0.12)
                : AppColors.divider,
          ),
        ),
      ),
      child: Row(
        children: [
          if (showBrand)
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: compact ? 30 : 34,
                    height: compact ? 30 : 34,
                    padding: EdgeInsets.all(compact ? 5 : 6),
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: SvgPicture.string(_logoSvg),
                  ),
                  SizedBox(width: compact ? 8 : 10),
                  Flexible(
                    child: Text(
                      'SpotyFa',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.titleLarge.copyWith(
                        fontSize: compact ? 16 : null,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            const Spacer(),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (userName.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: compact ? 68 : 140),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: Text(
                      userName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textPrimary,
                        fontSize: compact ? 12 : null,
                      ),
                    ),
                  ),
                ),
              IconButton(
                constraints: compact
                    ? const BoxConstraints.tightFor(width: 36, height: 36)
                    : null,
                padding: compact ? EdgeInsets.zero : const EdgeInsets.all(8),
                icon: Icon(
                  Icons.equalizer_rounded,
                  color: dspActive
                      ? AppColors.primary
                      : AppColors.textSecondary,
                  size: compact ? 20 : 22,
                ),
                tooltip: isEn ? 'Equalizer' : 'اکولایزر',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const EqualizerScreen()),
                  );
                },
              ),
              IconButton(
                constraints: compact
                    ? const BoxConstraints.tightFor(width: 36, height: 36)
                    : null,
                padding: compact ? EdgeInsets.zero : const EdgeInsets.all(8),
                icon: Icon(
                  Icons.sync_rounded,
                  color: AppColors.textSecondary,
                  size: compact ? 20 : 22,
                ),
                tooltip: isEn ? 'Rescan Music' : 'اسکن مجدد آهنگ‌ها',
                onPressed: () async {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        isEn
                            ? 'Updating music library...'
                            : 'در حال بررسی آهنگ‌های جدید...',
                      ),
                      duration: const Duration(seconds: 1),
                    ),
                  );
                  await ref.read(musicRepositoryProvider).syncDeviceSongs();
                  ref.invalidate(songsListProvider);
                  ref.invalidate(artistsListProvider);
                },
              ),
            ],
          ),
        ],
      ),
    );

    if (!glassEnabled) {
      return SafeArea(bottom: false, child: headerBar);
    }

    return SafeArea(
      bottom: false,
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: headerBar,
        ),
      ),
    );
  }
}
