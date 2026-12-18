import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/artwork_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/artwork_resolver.dart';
import '../../../data/models/song_model.dart';
import '../../providers/music_providers.dart';
import '../../providers/player_providers.dart';
import '../../widgets/song_menu.dart';
import '../player/now_playing_screen.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<SongModel> _searchResults = [];

  @override
  void initState() {
    super.initState();
    // بعد از build اولیه، همه آهنگ‌ها رو نشون بده
    Future.microtask(() {
      _onSearch('');
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearch(String query) {
    final songs = ref.read(allSongsProvider).maybeWhen(
          data: (songs) => songs,
          orElse: () => <SongModel>[],
        );

    final trimmedQuery = query.trim().toLowerCase();

    setState(() {
      if (trimmedQuery.isEmpty) {
        _searchResults = List.from(songs);
      } else {
        _searchResults = songs.where((song) {
          return song.title.toLowerCase().contains(trimmedQuery) ||
              song.artist.toLowerCase().contains(trimmedQuery) ||
              song.album.toLowerCase().contains(trimmedQuery);
        }).toList();
      }
    });
  }

  Future<void> _playSong(SongModel song) async {
    final songs = ref.read(allSongsProvider).maybeWhen(
          data: (songs) => songs,
          orElse: () => <SongModel>[],
        );

    final initialIndex = songs.indexWhere((s) => s.id == song.id);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const NowPlayingScreen(),
      ),
    );

    ref.read(playerProvider.notifier).playAllSongs(songs, initialIndex);
  }

  @override
  Widget build(BuildContext context) {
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
                'آهنگ‌ها',
                style: AppTextStyles.headline1,
              ),
              const SizedBox(height: 16),
              Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.tertiary,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        style: AppTextStyles.body1,
                        decoration: InputDecoration(
                          hintText: 'جستجوی موزیک...',
                          hintStyle: AppTextStyles.body2Secondary,
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        onChanged: _onSearch,
                      ),
                    ),
                    if (_searchController.text.isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          _searchController.clear();
                          _onSearch('');
                          FocusScope.of(context).unfocus();
                        },
                        child: const Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: AppColors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _searchResults.isEmpty
              ? Center(
                  child: Text(
                    'آهنگی پیدا نشد!',
                    style: AppTextStyles.body2Secondary,
                  ),
                )
              : ListView.builder(
                  itemExtent: 68,
                  addAutomaticKeepAlives: false,
                  addRepaintBoundaries: true,
                  addSemanticIndexes: false,
                  padding: const EdgeInsets.only(
                    left: 4,
                    right: 4,
                    bottom: 180,
                  ),
                  itemCount: _searchResults.length,
                  itemBuilder: (context, index) {
                    return _buildSongTile(_searchResults[index]);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSongTile(SongModel song) {
    // Primary: currentQueue + currentIndex | Fallback: currentSong
    final currentQueue = ref.watch(
      playerProvider.select((state) => state.currentQueue),
    );
    final currentIndex = ref.watch(
      playerProvider.select((state) => state.currentIndex),
    );
    final currentSong = ref.watch(
      playerProvider.select((state) => state.currentSong),
    );

    int? currentSongId;
    if (currentIndex >= 0 && currentIndex < currentQueue.length) {
      currentSongId = currentQueue[currentIndex].id;
    } else if (currentSong != null) {
      currentSongId = currentSong.id;
    }

    final isCurrentSong = currentSongId != null && currentSongId == song.id;

    return GestureDetector(
      onTap: () {
        _playSong(song);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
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
    // 1. Check disk cache first (sync - fast)
    final diskFile = resolveArtworkFileSync(song);
    if (diskFile != null && diskFile.existsSync()) {
      return Image.file(
        diskFile,
        fit: BoxFit.cover,
        cacheWidth: 96,
        gaplessPlayback: true,
        filterQuality: FilterQuality.low,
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
      color: AppColors.tertiary,
      child: const Icon(
        Icons.music_note_rounded,
        size: 24,
        color: AppColors.textSecondary,
      ),
    );
  }

  String _formatDuration(int milliseconds) {
    final duration = Duration(milliseconds: milliseconds);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}
