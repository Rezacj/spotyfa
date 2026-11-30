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
import '../albums/albums_screen.dart';
import '../favorites/favorites_screen.dart';
import '../player/now_playing_screen.dart';

final ArtworkCache _smallArtworkCache = ArtworkCache(maxSize: 100);

// Provider for cached artwork future to avoid race conditions
final songArtworkProvider = FutureProvider.family<Uint8List?, String>((ref, filePath) async {
  final audioQueryService = ref.watch(audioQueryServiceProvider);
  final song = await ref.watch(allSongsProvider.future).then((songs) => 
    songs.where((s) => s.filePath == filePath).firstOrNull);
  if (song == null) return null;
  final data = await audioQueryService.getArtworkBySong(song);
  _smallArtworkCache.put(filePath, data);
  return data;
});

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  @override
  Widget build(BuildContext context) {
    final songsAsync = ref.watch(allSongsProvider);

    return songsAsync.when(
      data: (songs) {
        return _buildContent(songs);
      },
      loading: () => const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      ),
      error: (error, stack) => Center(
        child: Text('خطا: $error'),
      ),
    );
  }

  Widget _buildContent(List<SongModel> songs) {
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
              Text(
                'کتابخانه موسیقی',
                style: AppTextStyles.headline1,
              ),
              const SizedBox(height: 16),
              _buildQuickAccessGrid(),
              Text(
                'همه آهنگ‌ها',
                style: AppTextStyles.headline4,
              ),
              const SizedBox(height: 12),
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

  Widget _buildSongTile(SongModel song, List<SongModel> allSongs) {
    // از currentQueue و currentIndex استفاده می‌کنیم که source of truth هستند
    // این از out-of-sync بودن currentSong در حین rebuild پس از resume جلوگیری می‌کند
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
            const SizedBox(width: 50),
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
          ],
        ),
      ),
    );
  }

  Widget _buildArtwork(SongModel song) {
    // Check memory cache first
    if (_smallArtworkCache.containsKey(song.filePath)) {
      final cached = _smallArtworkCache.get(song.filePath);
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

  Widget _buildQuickAccessGrid() {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 3.2,
      children: [
        _buildQuickAccessCard(
          icon: Icons.favorite_rounded,
          label: 'آهنگهای مورد علاقه',
          color: AppColors.error,
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => const FavoritesScreen(),
              ),
            );
          },
        ),
        _buildQuickAccessCard(
          icon: Icons.queue_music_rounded,
          label: 'پلی‌لیستهای من',
          color: AppColors.primary,
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => const AlbumsScreen(),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildQuickAccessCard({
    required IconData icon,
    required String label,
    required Color color,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.tertiary,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withOpacity(0.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                size: 20,
                color: color,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.body2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
