import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/artwork_cache.dart';
import '../../../data/datasources/local/audio_query_service.dart';
import '../../../data/datasources/local/isar_service.dart';
import '../../../data/models/song_model.dart';
import '../../providers/music_providers.dart';
import '../../providers/player_providers.dart';

final ArtworkCache _fullArtworkCache = ArtworkCache(maxSize: 30);

// Provider for cached artwork future to avoid race conditions (same as HomeScreen)
final songArtworkProvider = FutureProvider.family<Uint8List?, String>((ref, filePath) async {
  final audioQueryService = ref.watch(audioQueryServiceProvider);
  final song = await ref.watch(allSongsProvider.future).then((songs) => 
    songs.where((s) => s.filePath == filePath).firstOrNull);
  if (song == null) return null;
  final data = await audioQueryService.getArtworkBySong(song);
  _fullArtworkCache.put(filePath, data);
  return data;
});

class NowPlayingScreen extends ConsumerStatefulWidget {
  const NowPlayingScreen({super.key});

  @override
  ConsumerState<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends ConsumerState<NowPlayingScreen> {
  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerProvider);
    final currentSong = playerState.currentSong;
    final isarService = ref.watch(isarServiceProvider);
    final isFavorite = currentSong?.isFavorite ?? false;

    if (currentSong == null) {
      return Scaffold(
        backgroundColor: AppColors.secondary,
        body: const Center(
          child: Text('هیچ آهنگی در حال پخش نیست'),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.secondary,
      body: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.elevated,
                    AppColors.tertiary,
                    AppColors.secondary,
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.pop(context),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppColors.tertiary,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 24,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // کاور با AnimatedSwitcher
                Expanded(
                  child: Center(
                    child: RepaintBoundary(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 150),
                        transitionBuilder: (child, animation) {
                          return FadeTransition(
                            opacity: animation,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.95, end: 1.0)
                                  .animate(animation),
                              child: child,
                            ),
                          );
                        },
                        child: Container(
                          key: ValueKey(currentSong.id),
                          width: 300,
                          height: 300,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.4),
                                blurRadius: 20,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: _buildAlbumArt(currentSong, ref),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // اسم آهنگ با AnimatedSwitcher
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 150),
                  transitionBuilder: (child, animation) {
                    return FadeTransition(
                      opacity: animation,
                      child: child,
                    );
                  },
                  child: Column(
                    key: ValueKey(currentSong.id),
                    children: [
                      Text(
                        currentSong.title,
                        style: AppTextStyles.playerTitle,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        currentSong.artist,
                        style: AppTextStyles.playerArtist.copyWith(
                          fontSize: 18,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    children: [
                      Slider(
                        value: playerState.position.inSeconds
                            .toDouble()
                            .clamp(
                              0,
                              playerState.duration.inSeconds.toDouble() > 0
                                  ? playerState.duration.inSeconds.toDouble()
                                  : 1,
                            ),
                        max: playerState.duration.inSeconds.toDouble() > 0
                            ? playerState.duration.inSeconds.toDouble()
                            : 1,
                        onChanged: (value) {
                          ref
                              .read(playerProvider.notifier)
                              .seekTo(Duration(seconds: value.toInt()));
                        },
                        activeColor: AppColors.primary,
                        inactiveColor: AppColors.elevated,
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatDuration(playerState.position),
                            style: AppTextStyles.timeLabel,
                          ),
                          Text(
                            _formatDuration(playerState.duration),
                            style: AppTextStyles.timeLabel,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: () {
                          ref.read(playerProvider.notifier).toggleShuffle();
                        },
                        icon: Icon(
                          Icons.shuffle_rounded,
                          size: 24,
                          color: playerState.shuffleEnabled
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      ),
                      IconButton(
                        onPressed: () {
                          ref.read(playerProvider.notifier).previous();
                        },
                        icon: const Icon(
                          Icons.skip_next_rounded,
                          size: 32,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      // دکمه Play - بدون انیمیشن
                      GestureDetector(
                        onTap: () {
                          ref.read(playerProvider.notifier).togglePlayPause();
                        },
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: AppColors.primary.withOpacity(0.3),
                                blurRadius: 20,
                                spreadRadius: 2,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: SvgPicture.asset(
                                  'assets/icons/circle_button.svg',
                                  fit: BoxFit.contain,
                                ),
                              ),
                              Center(
                                child: Icon(
                                  playerState.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 36,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () {
                          ref.read(playerProvider.notifier).next();
                        },
                        icon: const Icon(
                          Icons.skip_previous_rounded,
                          size: 32,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      IconButton(
                        onPressed: () {
                          ref.read(playerProvider.notifier).toggleRepeat();
                        },
                        icon: Icon(
                          playerState.repeatMode == 2
                              ? Icons.repeat_one_rounded
                              : Icons.repeat_rounded,
                          size: 24,
                          color: playerState.repeatMode > 0
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: () async {
                          await _toggleFavorite(currentSong, isarService);
                        },
                        icon: Icon(
                          isFavorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 24,
                          color: isFavorite
                              ? AppColors.primary
                              : AppColors.textPrimary,
                        ),
                      ),
                      IconButton(
                        onPressed: () {},
                        icon: const Icon(
                          Icons.playlist_add_rounded,
                          size: 24,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleFavorite(
    SongModel song,
    IsarService isarService,
  ) async {
    try {
      song.isFavorite = !song.isFavorite;
      await isarService.saveSong(song);
      // Invalidate favorite songs provider to update UI
      ref.invalidate(favoriteSongsProvider);
      debugPrint('Favorite toggled: ${song.isFavorite}');
    } catch (e) {
      debugPrint('Error toggling favorite: $e');
    }
  }

  Widget _buildAlbumArt(SongModel song, WidgetRef ref) {
    // Check memory cache first
    if (_fullArtworkCache.containsKey(song.filePath)) {
      final cached = _fullArtworkCache.get(song.filePath);
      if (cached != null) {
        return Image.memory(
          cached,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (context, error, stack) => _placeholder(),
        );
      }
      return _placeholder();
    }

    // Check disk cache (albumArtPath)
    if (song.albumArtPath != null && song.albumArtPath!.isNotEmpty) {
      final file = File(song.albumArtPath!);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (context, error, stack) => _placeholder(),
        );
      }
    }

    // Use FutureBuilder with provider to avoid race conditions
    return Consumer(
      builder: (context, ref, child) {
        final artworkAsync = ref.watch(songArtworkProvider(song.filePath));
        return artworkAsync.when(
          data: (data) {
            if (data != null) {
              return Image.memory(
                data,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (context, error, stack) => _placeholder(),
              );
            }
            return _placeholder();
          },
          loading: () => _placeholder(),
          error: (error, stack) => _placeholder(),
        );
      },
    );
  }

  Widget _placeholder() {
    return Container(
      color: AppColors.elevated,
      child: const Icon(
        Icons.music_note_rounded,
        size: 120,
        color: AppColors.textSecondary,
      ),
    );
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}