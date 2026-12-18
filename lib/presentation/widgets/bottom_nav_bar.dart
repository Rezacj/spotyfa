import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';

class BottomNavBar extends ConsumerWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const BottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final glassEnabled = ref.watch(
      settingsProvider.select((s) => s.glassEffectEnabled),
    );

    final navContent = Container(
      decoration: BoxDecoration(
        color: glassEnabled
            ? AppColors.surface.withValues(alpha: 0.72)
            : AppColors.surface,
        border: Border(
          top: BorderSide(
            color: glassEnabled
                ? Colors.white.withValues(alpha: 0.14)
                : AppColors.divider,
          ),
        ),
      ),
      child: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: onTap,
        backgroundColor: Colors.transparent,
        indicatorColor: AppColors.primary.withValues(alpha: 0.14),
        elevation: 0,
        height: 66,
        destinations: [
          NavigationDestination(
            icon: const Icon(
              Icons.home_outlined,
              color: AppColors.textSecondary,
            ),
            selectedIcon: const Icon(
              Icons.home_rounded,
              color: AppColors.primary,
            ),
            label: isEn ? 'Home' : 'خانه',
          ),
          NavigationDestination(
            icon: const Icon(
              Icons.search_rounded,
              color: AppColors.textSecondary,
            ),
            selectedIcon: const Icon(
              Icons.search_rounded,
              color: AppColors.primary,
            ),
            label: isEn ? 'Search' : 'جستجو',
          ),
          NavigationDestination(
            icon: const Icon(
              Icons.library_music_outlined,
              color: AppColors.textSecondary,
            ),
            selectedIcon: const Icon(
              Icons.library_music_rounded,
              color: AppColors.primary,
            ),
            label: isEn ? 'Albums' : 'آلبوم‌ها',
          ),
          NavigationDestination(
            icon: const Icon(
              Icons.settings_outlined,
              color: AppColors.textSecondary,
            ),
            selectedIcon: const Icon(
              Icons.settings_rounded,
              color: AppColors.primary,
            ),
            label: isEn ? 'Settings' : 'تنظیمات',
          ),
        ],
      ),
    );

    if (!glassEnabled) return navContent;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: navContent,
      ),
    );
  }
}
