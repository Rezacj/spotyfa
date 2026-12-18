import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/artwork_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/artwork_resolver.dart';
import '../../data/models/song_model.dart';
import '../providers/player_providers.dart';

class MiniPlayer extends ConsumerStatefulWidget {
  final VoidCallback? onTap;

  const MiniPlayer({
    super.key,
    this.onTap,
  });

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer> {
  final ValueNotifier<double> _dragOffset = ValueNotifier(0);

  @override
  void dispose() {
    _dragOffset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerProvider);
    final currentSong = playerState.currentSong;

    if (currentSong == null) {
      return const SizedBox.shrink();
    }

    return GestureDetector(
      onTap: widget.onTap,
      onHorizontalDragUpdate: (details) {
        _dragOffset.value += details.delta.dx;
      },
      onHorizontalDragEnd: (details) {
        final currentOffset = _dragOffset.value;
        if (currentOffset.abs() > 100) {
          _dragOffset.value = currentOffset > 0 ? 600 : -600;
          Future.delayed(const Duration(milliseconds: 200), () {
            if (mounted) {
              ref.read(playerProvider.notifier).stopAndClear();
              _dragOffset.value = 0;
            }
          });
        } else {
          _dragOffset.value = 0;
        }
      },
      // =============================================
      // ValueListenableBuilder فقط برای Transform
      // =============================================
      child: ValueListenableBuilder<double>(
        valueListenable: _dragOffset,
        builder: (context, offset, child) {
          return Transform.translate(
            offset: Offset(offset, 0),
            child: child,
          );
        },
        // =============================================
        // کل محتوا به عنوان child - هرگز rebuild نمیشه
        // =============================================
        child: _buildStaticContent(currentSong, playerState),
      ),
    );
  }

  // =============================================
  // محتوای ثابت - فقط یکبار ساخته میشه
  // =============================================
  Widget _buildStaticContent(SongModel song, PlayerState state) {
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Container(
          height: 64, // Added 4px for progress bar
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: AppColors.tertiary.withOpacity(0.85),
            border: Border.all(
              color: Colors.white.withOpacity(0.08),
              width: 0.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.15),
                blurRadius: 12,
                spreadRadius: -4,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Stack(
            children: [
              // =============================================
              // رفلکشن بالا - خط روشن
              // =============================================
              Positioned(
                top: 0,
                left: 20,
                right: 20,
                child: IgnorePointer(
                  child: Container(
                    height: 1,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          Colors.white.withOpacity(0.25),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // =============================================
              // نوار پیشرفت (Progress Bar) - در پایین
              // =============================================
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: _buildProgressBar(state),
              ),
              // Content
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: _buildAlbumArt(song, ref),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            style: AppTextStyles.miniPlayerTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            song.artist,
                            style: AppTextStyles.miniPlayerArtist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: () {
                        ref.read(playerProvider.notifier).togglePlayPause();
                      },
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: state.isPlaying
                              ? AppColors.primary.withOpacity(0.15)
                              : Colors.white.withOpacity(0.06),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          state.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 20,
                          color: state.isPlaying
                              ? AppColors.primary
                              : Colors.white,
                        ),
                      ),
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

  // =============================================
  // 📊 نوار پیشرفت مینی پلیر
  // =============================================
  Widget _buildProgressBar(PlayerState state) {
    final progress = state.duration.inMilliseconds > 0
        ? (state.position.inMilliseconds / state.duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return Container(
      height: 4,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(20),
          bottomRight: Radius.circular(20),
        ),
      ),
      child: Stack(
        children: [
          // پس‌زمینه
          Container(
            height: 4,
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(20),
                bottomRight: Radius.circular(20),
              ),
            ),
          ),
          // پیشرفت
          AnimatedContainer(
            duration: const Duration(milliseconds: 16),
            width: double.infinity,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: progress,
              child: Container(
                height: 4,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.primary,
                      AppColors.primary.withOpacity(0.7),
                    ],
                  ),
                  borderRadius: BorderRadius.only(
                    bottomLeft: Radius.circular(progress > 0.01 ? 20 : 0),
                    bottomRight: Radius.circular(progress >= 1.0 ? 20 : 0),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlbumArt(SongModel song, WidgetRef ref) {
    // 1. Check disk cache first (sync - fast)
    final diskFile = resolveArtworkFileSync(song);
    if (diskFile != null && diskFile.existsSync()) {
      return Image.file(
        diskFile,
        fit: BoxFit.cover,
        cacheWidth: 96,
        gaplessPlayback: true,
        filterQuality: FilterQuality.none,
        errorBuilder: (context, error, stack) => _placeholder(),
      );
    }

    // 2. Not in cache - show placeholder and trigger background fetch
    return Consumer(
      builder: (context, ref, child) {
        final artworkProvider = _songArtworkProvider(song);
        final artworkAsync = ref.watch(artworkProvider);
        return artworkAsync.when(
          data: (file) {
            if (file != null && file.existsSync()) {
              return Image.file(
                file,
                fit: BoxFit.cover,
                cacheWidth: 96,
                gaplessPlayback: true,
                filterQuality: FilterQuality.none,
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

  // Provider that resolves artwork - checks disk cache, fetches in background if missing
  FutureProvider<File?> _songArtworkProvider(SongModel song) {
    return FutureProvider<File?>((ref) async {
      final artworkService = ref.watch(artworkServiceProvider);
      
      // First check if already cached on disk (async check)
      if (song.albumId != null) {
        final cached = await ArtworkService.getCachedArtworkFile(song.albumId!);
        if (cached != null) return cached;
        
        // Not cached - fetch and cache in background
        return await artworkService.fetchAndCacheArtworkForSong(song);
      }
      return null;
    });
  }

  Widget _placeholder() {
    return Container(
      color: AppColors.elevated,
      child: const Icon(
        Icons.music_note_rounded,
        size: 22,
        color: Colors.white70,
      ),
    );
  }
}
