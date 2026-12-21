import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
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
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );

    if (song == null) {
      return const SizedBox.shrink();
    }

    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;

    final card = _MiniPlayerSurface(
      margin: EdgeInsets.fromLTRB(
        responsive.horizontalPadding,
        0,
        responsive.horizontalPadding,
        compact ? 8 : 10,
      ),
      borderRadius: SpotyGlassStyle.floatingRadius,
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
                // Media transport controls stay visually LTR in every locale
                // so the previous control is always on the left with a
                // previous-track icon and next is on the right, never mirrored
                // into looking like the opposite action in RTL layouts.
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                    IconButton(
                      key: const ValueKey('mini_player_previous_button'),
                      constraints: BoxConstraints.tightFor(
                        width: compact ? 30 : 36,
                        height: compact ? 34 : 40,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.skip_previous_rounded,
                        size: compact ? 22 : 25,
                        color: Colors.white,
                      ),
                      tooltip: isEn ? 'Previous' : 'آهنگ قبلی',
                      onPressed: () =>
                          ref.read(playerNotifierProvider.notifier).previous(),
                    ),
                    IconButton(
                      key: const ValueKey('mini_player_play_pause_button'),
                      constraints: BoxConstraints.tightFor(
                        width: compact ? 34 : 40,
                        height: compact ? 34 : 40,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: compact ? 25 : 28,
                        color: Colors.white,
                      ),
                      tooltip: isPlaying
                          ? (isEn ? 'Pause' : 'توقف')
                          : (isEn ? 'Play' : 'پخش'),
                      onPressed: () =>
                          ref.read(playerNotifierProvider.notifier).playPause(),
                    ),
                    IconButton(
                      key: const ValueKey('mini_player_next_button'),
                      constraints: BoxConstraints.tightFor(
                        width: compact ? 30 : 36,
                        height: compact ? 34 : 40,
                      ),
                      padding: EdgeInsets.zero,
                      icon: Icon(
                        Icons.skip_next_rounded,
                        size: compact ? 22 : 25,
                        color: Colors.white,
                      ),
                      tooltip: isEn ? 'Next' : 'آهنگ بعدی',
                      onPressed: () =>
                          ref.read(playerNotifierProvider.notifier).next(),
                    ),
                    ],
                  ),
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

/// Glass-aware surface used exclusively by the mini player.
///
/// The BackdropFilter is tightly clipped to the mini player card and is only
/// instantiated when the user explicitly enables the global glass effect.
class _MiniPlayerSurface extends ConsumerWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? margin;

  const _MiniPlayerSurface({
    required this.child,
    required this.borderRadius,
    required this.margin,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassEnabled = ref.watch(
      settingsProvider.select((s) => s.glassEffectEnabled),
    );

    if (!glassEnabled) {
      return Container(
        margin: margin,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: SpotyGlassStyle.solidGradient,
          borderRadius: borderRadius,
          border: Border.all(color: SpotyGlassStyle.borderColor),
          boxShadow: SpotyGlassStyle.shadows,
        ),
        child: child,
      );
    }

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: SpotyGlassStyle.shadows,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: SpotyGlassStyle.blurSigma,
            sigmaY: SpotyGlassStyle.blurSigma,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: SpotyGlassStyle.gradient,
              borderRadius: borderRadius,
              border: Border.all(color: SpotyGlassStyle.borderColor),
            ),
            child: child,
          ),
        ),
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
