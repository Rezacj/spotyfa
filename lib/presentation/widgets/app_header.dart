import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/screens/equalizer/equalizer_screen.dart';

class AppHeader extends ConsumerWidget {
  final bool showBrand;
  final bool showUserName;
  final bool showEqualizer;

  const AppHeader({
    super.key,
    this.showBrand = true,
    this.showUserName = true,
    this.showEqualizer = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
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
      decoration: const BoxDecoration(
        color: AppColors.background,
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          if (showBrand)
            Expanded(
              child: Row(
                children: [
                  ClipOval(
                    child: Image.asset(
                      'assets/app_icon.png',
                      width: compact ? 30 : 34,
                      height: compact ? 30 : 34,
                      fit: BoxFit.contain,
                    ),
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
              if (showUserName && userName.isNotEmpty)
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
              if (showEqualizer)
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

    return SafeArea(bottom: false, child: headerBar);
  }
}
