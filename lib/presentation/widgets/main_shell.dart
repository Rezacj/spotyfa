import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/providers/transfer_providers.dart';
import 'package:spotyfa/presentation/screens/albums/albums_screen.dart';
import 'package:spotyfa/presentation/screens/equalizer/equalizer_screen.dart';
import 'package:spotyfa/presentation/screens/home/home_screen.dart';
import 'package:spotyfa/presentation/screens/search/search_screen.dart';
import 'package:spotyfa/presentation/screens/settings/local_transfer_screen.dart';
import 'package:spotyfa/presentation/screens/settings/settings_screen.dart';
import 'package:spotyfa/presentation/widgets/app_header.dart';
import 'package:spotyfa/presentation/widgets/bottom_nav_bar.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';
import 'package:spotyfa/presentation/widgets/mini_player.dart';

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _currentTabIndex = 0;

  static const String _logoSvg = '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M5 9.5C9.5 8 14.5 8.3 18.5 10.5" stroke="black" stroke-width="2.2" stroke-linecap="round"/>
  <path d="M6.5 13C10.2 11.8 14.2 12 17.3 13.8" stroke="black" stroke-width="1.9" stroke-linecap="round"/>
  <path d="M8 16.2C10.8 15.3 13.8 15.5 16 16.8" stroke="black" stroke-width="1.7" stroke-linecap="round"/>
</svg>
''';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final songs = ref.read(songsListProvider).valueOrNull;
      if (songs != null && songs.isNotEmpty) {
        ref
            .read(playerNotifierProvider.notifier)
            .restoreLastPlayedIfNeeded(songs);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Surface friendly playback errors once without leaking technical exceptions
    ref.listen<String?>(playerNotifierProvider.select((s) => s.errorMessage), (
      previous,
      next,
    ) {
      if (next != null && next != previous && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next),
            backgroundColor: AppColors.error,
            duration: const Duration(seconds: 3),
          ),
        );
        ref.read(playerNotifierProvider.notifier).clearError();
      }
    });

    // Restore last played song cleanly when library loads asynchronously
    ref.listen(songsListProvider, (_, next) {
      next.whenData((songs) {
        if (songs.isNotEmpty) {
          ref
              .read(playerNotifierProvider.notifier)
              .restoreLastPlayedIfNeeded(songs);
        }
      });
    });

    // Present explicit approval dialog whenever a nearby device sends a transfer offer
    ref.listen(
      localTransferNotifierProvider.select((s) => s.pendingIncomingOffer),
      (previous, offer) {
        if (offer != null && offer != previous && mounted) {
          final isEn = ref.read(settingsProvider).localeCode == 'en';
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => IncomingTransferApprovalDialog(
              offer: offer,
              isEn: isEn,
              onAccept: () {
                ref
                    .read(localTransferNotifierProvider.notifier)
                    .respondToOffer(offer.sessionId, accept: true);
                Navigator.of(ctx).pop();
              },
              onDecline: () {
                ref
                    .read(localTransferNotifierProvider.notifier)
                    .respondToOffer(offer.sessionId, accept: false);
                Navigator.of(ctx).pop();
              },
            ),
          );
        }
      },
    );

    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final responsive = ResponsiveLayout.of(context);
    final padding = MediaQuery.paddingOf(context);

    final screens = [
      HomeScreen(onOpenAlbumsTab: () => setState(() => _currentTabIndex = 2)),
      const SearchScreen(),
      const AlbumsScreen(),
      const SettingsScreen(),
    ];

    // Freeze tickers for inactive tabs so offscreen Equalizer animations pause cleanly
    final tabStack = IndexedStack(
      index: _currentTabIndex,
      children: [
        for (var i = 0; i < screens.length; i++)
          TickerMode(enabled: _currentTabIndex == i, child: screens[i]),
      ],
    );

    if (responsive.useDesktopSidebar) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Row(
          children: [
            _DesktopSidebar(
              currentIndex: _currentTabIndex,
              isEn: isEn,
              logoSvg: _logoSvg,
              onSelectTab: (index) => setState(() => _currentTabIndex = index),
            ),
            Expanded(
              child: Column(
                children: [
                  SizedBox(
                    height: 60 + padding.top,
                    child: const AppHeader(showBrand: false),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        tabStack,
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 12 + padding.bottom,
                          child: const MiniPlayer(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (responsive.useNavigationRail) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: PreferredSize(
          preferredSize: Size.fromHeight(60 + padding.top),
          child: const AppHeader(),
        ),
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _currentTabIndex,
              onDestinationSelected: (index) =>
                  setState(() => _currentTabIndex = index),
              backgroundColor: AppColors.surface,
              indicatorColor: AppColors.primary.withValues(alpha: 0.16),
              labelType: NavigationRailLabelType.all,
              selectedIconTheme: const IconThemeData(color: AppColors.primary),
              unselectedIconTheme: const IconThemeData(
                color: AppColors.textSecondary,
              ),
              selectedLabelTextStyle: AppTextStyles.caption.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w700,
              ),
              unselectedLabelTextStyle: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
              destinations: [
                NavigationRailDestination(
                  icon: const Icon(Icons.home_outlined),
                  selectedIcon: const Icon(Icons.home_rounded),
                  label: Text(isEn ? 'Home' : 'خانه'),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.search_rounded),
                  selectedIcon: const Icon(Icons.search_rounded),
                  label: Text(isEn ? 'Search' : 'جستجو'),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.library_music_outlined),
                  selectedIcon: const Icon(Icons.library_music_rounded),
                  label: Text(isEn ? 'Albums' : 'آلبوم‌ها'),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.settings_outlined),
                  selectedIcon: const Icon(Icons.settings_rounded),
                  label: Text(isEn ? 'Settings' : 'تنظیمات'),
                ),
              ],
            ),
            const VerticalDivider(width: 1, color: AppColors.divider),
            Expanded(
              child: Stack(
                children: [
                  tabStack,
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 12 + padding.bottom,
                    child: const MiniPlayer(),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      extendBody: true,
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(60 + padding.top),
        child: const AppHeader(),
      ),
      body: Stack(
        children: [
          tabStack,
          Positioned(
            left: 0,
            right: 0,
            bottom: 66 + padding.bottom,
            child: const MiniPlayer(),
          ),
        ],
      ),
      bottomNavigationBar: BottomNavBar(
        currentIndex: _currentTabIndex,
        onTap: (index) => setState(() => _currentTabIndex = index),
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  final int currentIndex;
  final bool isEn;
  final String logoSvg;
  final ValueChanged<int> onSelectTab;

  const _DesktopSidebar({
    required this.currentIndex,
    required this.isEn,
    required this.logoSvg,
    required this.onSelectTab,
  });

  @override
  Widget build(BuildContext context) {
    final destinations = [
      (
        icon: Icons.home_outlined,
        selectedIcon: Icons.home_rounded,
        label: isEn ? 'Home' : 'خانه',
      ),
      (
        icon: Icons.search_rounded,
        selectedIcon: Icons.search_rounded,
        label: isEn ? 'Search' : 'جستجو',
      ),
      (
        icon: Icons.library_music_outlined,
        selectedIcon: Icons.library_music_rounded,
        label: isEn ? 'Albums' : 'آلبوم‌ها',
      ),
      (
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings_rounded,
        label: isEn ? 'Settings' : 'تنظیمات',
      ),
    ];

    return Container(
      width: 236,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: BorderDirectional(end: BorderSide(color: AppColors.divider)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: SvgPicture.string(logoSvg),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text('SpotyFa', style: AppTextStyles.titleLarge),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              for (var i = 0; i < destinations.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: _DesktopNavTile(
                    icon: currentIndex == i
                        ? destinations[i].selectedIcon
                        : destinations[i].icon,
                    label: destinations[i].label,
                    selected: currentIndex == i,
                    onTap: () => onSelectTab(i),
                  ),
                ),
              const Spacer(),
              GlassContainer(
                solidColor: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.wifi_tethering_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      title: Text(
                        isEn ? 'Local Transfer' : 'انتقال محلی',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const LocalTransferScreen(),
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.equalizer_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      title: Text(
                        isEn ? 'Equalizer' : 'اکولایزر',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const EqualizerScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopNavTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _DesktopNavTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                icon,
                color: selected ? AppColors.primary : AppColors.textSecondary,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: AppTextStyles.titleMedium.copyWith(
                    color: selected ? AppColors.primary : AppColors.textPrimary,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
