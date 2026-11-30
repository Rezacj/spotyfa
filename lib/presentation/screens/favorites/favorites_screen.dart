import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/artwork_cache.dart';
import '../../../data/datasources/local/audio_query_service.dart';
import '../../../data/models/song_model.dart';
import '../../providers/music_providers.dart';
import '../../providers/player_providers.dart';
import '../../widgets/song_menu.dart';
import '../player/now_playing_screen.dart';

final ArtworkCache _favoriteArtworkCache = ArtworkCache(maxSize: 80);

// Provider for cached artwork future to avoid race conditions
final songArtworkProvider = FutureProvider.family<Uint8List?, String>((ref, filePath) async {
  final audioQueryService = ref.watch(audioQueryServiceProvider);
  final song = await ref.watch(allSongsProvider.future).then((songs) => 
    songs.where((s) => s.filePath == filePath).firstOrNull);
  if (song == null) return null;
  final data = await audioQueryService.getArtworkBySong(song);
  _favoriteArtworkCache.put(filePath, data);
  return data;
});

class FavoritesScreen extends ConsumerStatefulWidget {
  const FavoritesScreen({super.key});

  @override
  ConsumerState<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends ConsumerState<FavoritesScreen> {
  @override
  Widget build(BuildContext context) {
    final favoritesAsync = ref.watch(favoriteSongsProvider);

    return Scaffold(
      backgroundColor: AppColors.secondary,
      body: favoritesAsync.when(
        data: (songs) => _buildContent(songs),
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (error, stack) => Center(
          child: Text('خطا: $error'),
        ),
      ),
    );
  }

  Widget _buildContent(List<SongModel> songs) {
    if (songs.isEmpty) {
      return _buildEmptyState();
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: 48,
            left: 16,
            right: 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.favorite_rounded,
                    color: AppColors.error,
                    size: 28,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'آهنگ‌های مورد علاقه',
                    style: AppTextStyles.headline2,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${songs.length} آهنگ',
                style: AppTextStyles.caption,
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemExtent: 68,
            addAutomaticKeepAlives: false,
            addRepaintBoundaries: true,
            addSemanticIndexes: false,
            padding: const EdgeInsets.only(
              left: 4,
              right: 4,
              bottom: 180,
            ),
            itemCount: songs.length,
            itemBuilder: (context, index) {
              return _buildSongTile(songs[index], songs);
            },
          ),
        ),
      ],
    );
  }

  // =============================================
  // 🫙 حالت خالی
  // =============================================
  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 100,
            height: 100,
            decoration: BoxDecoration(
              color: AppColors.error.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.favorite_border_rounded,
              size: 48,
              color: AppColors.error,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'هنوز آهنگی لایک نکردی!',
            style: AppTextStyles.headline4,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'آهنگ‌های مورد علاقه‌ات اینجا نمایش داده میشن',
            style: AppTextStyles.body2Secondary,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // =============================================
  // 🎵 آیتم آهنگ - مثل صفحه خانه
  // =============================================
  Widget _buildSongTile(SongModel song, List<SongModel> allSongs) {
    // از currentQueue و currentIndex استفاده می‌کنیم که source of truth هستند
    final currentQueue = ref.watch(
      playerProvider.select((state) => state.currentQueue),
    );
    final currentIndex = ref.watch(
      playerProvider.select((state) => state.currentIndex),
    );
    final currentSongId = (currentIndex >= 0 && currentIndex < currentQueue.length)
        ? currentQueue[currentIndex].id
        : null;
    final isCurrentSong = currentSongId == song.id;

    return GestureDetector(
      onTap: () {
        _playSong(song, allSongs);
      },
      child: Container(
        height: 64,
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: isCurrentSong
              ? AppColors.primary.withOpacity(0.1)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.tertiary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: _buildArtwork(song),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    style: AppTextStyles.songTitle.copyWith(
                      color: isCurrentSong
                          ? AppColors.primary
                          : AppColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    song.artist,
                    style: AppTextStyles.songArtist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (isCurrentSong)
              const Icon(
                Icons.graphic_eq_rounded,
                size: 20,
                color: AppColors.primary,
              )
            else
              Text(
                _formatDuration(song.duration),
                style: AppTextStyles.caption,
              ),
            // منوی سه نقطه
            GestureDetector(
              onTap: () {
                showSongMenu(context, ref, song);
              },
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(
                  Icons.more_vert_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildArtwork(SongModel song) {
    // Check memory cache first
    if (_favoriteArtworkCache.containsKey(song.filePath)) {
      final cached = _favoriteArtworkCache.get(song.filePath);
      if (cached != null) {
        return Image.memory(
          cached,
          fit: BoxFit.cover,
          cacheWidth: 96,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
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
          cacheWidth: 96,
          gaplessPlayback: true,
          filterQuality: FilterQuality.low,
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
                cacheWidth: 96,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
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
      color: AppColors.tertiary,
      child: const Icon(
        Icons.music_note_rounded,
        size: 24,
        color: AppColors.textSecondary,
      ),
    );
  }

  Future<void> _playSong(SongModel song, List<SongModel> allSongs) async {
    final initialIndex = allSongs.indexWhere((s) => s.id == song.id);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const NowPlayingScreen(),
      ),
    );

    ref.read(playerProvider.notifier).playAllSongs(allSongs, initialIndex);
  }

  String _formatDuration(int milliseconds) {
    final duration = Duration(milliseconds: milliseconds);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

