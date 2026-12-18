import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/screens/player/now_playing_screen.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(playerNotifierProvider.select((s) => s.currentSong));
    final isPlaying = ref.watch(
      playerNotifierProvider.select((s) => s.isPlaying),
    );

    if (song == null) {
      return const SizedBox.shrink();
    }

    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;

    final card = GlassContainer(
      margin: EdgeInsets.fromLTRB(
        responsive.horizontalPadding,
        0,
        responsive.horizontalPadding,
        compact ? 8 : 10,
      ),
      solidColor: AppColors.surfaceElevated,
      glassOpacity: 0.78,
      blurSigma: 16,
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [
        BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 6)),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 10,
              vertical: compact ? 6 : 8,
            ),
            child: Row(
              children: [
                ArtworkCache.buildArtwork(
                  song.audioId,
                  uri: song.uri,
                  title: song.title,
                  artist: song.artist,
                  quality: ArtworkQuality.thumbnail,
                  size: compact ? 40 : 44,
                  borderRadius: 8,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.titleMedium.copyWith(
                          fontSize: compact ? 12 : 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: compact ? 10 : 11,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  constraints: compact
                      ? const BoxConstraints.tightFor(width: 34, height: 34)
                      : null,
                  padding: compact ? EdgeInsets.zero : const EdgeInsets.all(8),
                  icon: Icon(
                    song.isFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: compact ? 18 : 20,
                    color: song.isFavorite
                        ? AppColors.primary
                        : AppColors.textMuted,
                  ),
                  onPressed: () {
                    ref
                        .read(playerNotifierProvider.notifier)
                        .toggleFavoriteForSong(song.audioId);
                  },
                ),
                IconButton(
                  constraints: compact
                      ? const BoxConstraints.tightFor(width: 36, height: 36)
                      : null,
                  padding: compact ? EdgeInsets.zero : const EdgeInsets.all(8),
                  icon: Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    size: compact ? 25 : 28,
                    color: Colors.white,
                  ),
                  onPressed: () =>
                      ref.read(playerNotifierProvider.notifier).playPause(),
                ),
              ],
            ),
          ),
          const _MiniPlayerProgressBar(),
        ],
      ),
    );

    final interactive = Dismissible(
      key: ValueKey('mini_player_${song.audioId}'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) {
        ref.read(playerNotifierProvider.notifier).stopAndDismiss();
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () {
            Navigator.of(context).push(
              PageRouteBuilder(
                pageBuilder: (_, __, ___) => const NowPlayingScreen(),
                transitionsBuilder: (_, animation, __, child) {
                  return SlideTransition(
                    position:
                        Tween<Offset>(
                          begin: const Offset(0, 1),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOutCubic,
                          ),
                        ),
                    child: child,
                  );
                },
              ),
            );
          },
          child: card,
        ),
      ),
    );

    if (responsive.miniPlayerMaxWidth.isInfinite) {
      return interactive;
    }

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: responsive.miniPlayerMaxWidth),
        child: interactive,
      ),
    );
  }
}

class _MiniPlayerProgressBar extends ConsumerWidget {
  const _MiniPlayerProgressBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(
      playerNotifierProvider.select((s) => s.position),
    );
    final duration = ref.watch(
      playerNotifierProvider.select((s) => s.duration),
    );

    final progress = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: LinearProgressIndicator(
        value: progress,
        backgroundColor: Colors.white10,
        valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
        minHeight: 2.5,
      ),
    );
  }
}
