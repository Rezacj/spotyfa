import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../providers/music_providers.dart';
import '../providers/player_providers.dart';
import '../screens/player/now_playing_screen.dart';
import 'app_header.dart';
import 'bottom_nav_bar.dart';
import 'mini_player.dart';

class MainShell extends ConsumerStatefulWidget {
  final Widget child;
  final int currentIndex;
  final Function(int) onNavTap;

  const MainShell({
    super.key,
    required this.child,
    required this.currentIndex,
    required this.onNavTap,
  });

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.secondary,
      body: Stack(
        children: [
          // =============================================
          // محتوا با AnimatedSwitcher - ترنزیشن از اینجا
          // =============================================
          Positioned.fill(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              transitionBuilder: (child, animation) {
                return ScaleTransition(
                  scale:
                      Tween<double>(begin: 0.95, end: 1.0).animate(animation),
                  child: FadeTransition(
                    opacity: animation,
                    child: child,
                  ),
                );
              },
              child: KeyedSubtree(
                key: ValueKey(widget.currentIndex),
                child: widget.child,
              ),
            ),
          ),
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AppHeader(),
          ),
          Positioned(
            bottom: 110,
            left: 0,
            right: 0,
            child: RepaintBoundary(
              child: MiniPlayer(
                onTap: () {
                  final playerState = ref.read(playerProvider);
                  final currentSong = playerState.currentSong;
                  if (currentSong != null) {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => NowPlayingScreen(
                          song: currentSong,
                          allSongs: ref.read(allSongsProvider).maybeWhen(
                                data: (songs) => songs,
                                orElse: () => [currentSong],
                              ),
                        ),
                      ),
                    );
                  }
                },
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: RepaintBoundary(
              child: BottomNavBar(
                currentIndex: widget.currentIndex,
                onTap: widget.onNavTap,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
