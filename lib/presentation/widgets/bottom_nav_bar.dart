import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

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
    final responsive = ResponsiveLayout.of(context);

    final navContent = ClipRRect(
      borderRadius: SpotyGlassStyle.floatingRadius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: glassEnabled
              ? SpotyGlassStyle.gradient
              : SpotyGlassStyle.solidGradient,
          borderRadius: SpotyGlassStyle.floatingRadius,
          border: Border.all(color: SpotyGlassStyle.borderColor),
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            indicatorColor: AppColors.primary.withValues(alpha: 0.16),
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return TextStyle(
                color: selected
                    ? AppColors.primary
                    : AppColors.textSecondary,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              );
            }),
            iconTheme: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return IconThemeData(
                color: selected
                    ? AppColors.primary
                    : AppColors.textSecondary,
              );
            }),
          ),
          child: NavigationBar(
            selectedIndex: currentIndex,
            onDestinationSelected: onTap,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            shadowColor: Colors.transparent,
            indicatorColor: AppColors.primary.withValues(alpha: 0.16),
            elevation: 0,
            height: 66,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.home_outlined),
                selectedIcon: const Icon(Icons.home_rounded),
                label: isEn ? 'Home' : 'خانه',
              ),
              NavigationDestination(
                icon: const Icon(Icons.search_rounded),
                selectedIcon: const Icon(Icons.search_rounded),
                label: isEn ? 'Search' : 'جستجو',
              ),
              NavigationDestination(
                icon: const Icon(Icons.library_music_outlined),
                selectedIcon: const Icon(Icons.library_music_rounded),
                label: isEn ? 'Albums' : 'آلبوم‌ها',
              ),
              NavigationDestination(
                icon: const Icon(Icons.settings_outlined),
                selectedIcon: const Icon(Icons.settings_rounded),
                label: isEn ? 'Settings' : 'تنظیمات',
              ),
            ],
          ),
        ),
      ),
    );

    final floatingPanel = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: SpotyGlassStyle.floatingRadius,
        boxShadow: SpotyGlassStyle.shadows,
      ),
      child: glassEnabled
          ? ClipRRect(
              borderRadius: SpotyGlassStyle.floatingRadius,
              child: BackdropFilter(
                filter: ImageFilter.blur(
                  sigmaX: SpotyGlassStyle.blurSigma,
                  sigmaY: SpotyGlassStyle.blurSigma,
                ),
                child: navContent,
              ),
            )
          : navContent,
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          responsive.horizontalPadding,
          0,
          responsive.horizontalPadding,
          8,
        ),
        child: floatingPanel,
      ),
    );
  }
}
