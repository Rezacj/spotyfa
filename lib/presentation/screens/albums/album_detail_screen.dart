import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/artwork_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/artwork_resolver.dart';
import '../../../data/datasources/local/isar_service.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/song_model.dart';
import '../../providers/music_providers.dart';
import '../../providers/player_providers.dart';
import '../../widgets/song_menu.dart';
import '../player/now_playing_screen.dart';

class AlbumDetailScreen extends ConsumerStatefulWidget {
  final AlbumModel album;

  const AlbumDetailScreen({super.key, required this.album});

  @override
  ConsumerState<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends ConsumerState<AlbumDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  bool _showStickyTitle = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.offset > 200) {
      if (!_showStickyTitle) {
        setState(() {
          _showStickyTitle = true;
        });
      }
    } else {
      if (_showStickyTitle) {
        setState(() {
          _showStickyTitle = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final songsAsync = ref.watch(albumSongsProvider(widget.album.id));

    return Scaffold(
      backgroundColor: AppColors.secondary,
      body: songsAsync.when(
        data: (songs) {
          return CustomScrollView(
            controller: _scrollController,
            slivers: [
              // =============================================
              // AppBar
              // =============================================
              SliverAppBar(
                backgroundColor: AppColors.secondary,
                pinned: true,
                leading: GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 20,
                    color: AppColors.textPrimary,
                  ),
                ),
                title: AnimatedOpacity(
                  opacity: _showStickyTitle ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    widget.album.name,
                    style: AppTextStyles.headline5,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                actions: [
                  IconButton(
                    onPressed: () {},
                    icon: const Icon(
                      Icons.more_vert_rounded,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              // =============================================
              // Header
              // =============================================
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    const SizedBox(height: 20),
                    // کاور آلبوم
                    Center(
                      child: Container(
                        width: 240,
                        height: 240,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.5),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: _buildAlbumCover(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    // اسم آلبوم
                    Text(
                      widget.album.name,
                      style: AppTextStyles.headline3,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    // نام هنرمند
                    Text(
                      widget.album.artist,
                      style: AppTextStyles.body2.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 24),
                    // دکمه‌های عملیات
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => _playAll(songs),
                          icon: const Icon(
                            Icons.play_arrow_rounded,
                            size: 20,
                          ),
                          label: const Text('پخش همه'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton.icon(
                          onPressed: () => _playShuffled(songs),
                          icon: const Icon(
                            Icons.shuffle_rounded,
                            size: 20,
                          ),
                          label: const Text('پخش تصادفی'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textPrimary,
                            side: const BorderSide(color: AppColors.elevated),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
              // =============================================
              // Track List
              // =============================================
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final song = songs[index];
                    return _buildTrackTile(song, songs, index);
                  },
                  childCount: songs.length,
                ),
              ),
            ],
          );
        },
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (error, stack) => Center(
          child: Text('خطا: $error'),
        ),
      ),
    );
  }

  Widget _buildAlbumCover() {
    // 1. Check disk cache first (sync - fast)
    final diskFile = resolveAlbumArtworkFileSync(widget.album);
    if (diskFile != null && diskFile.existsSync()) {
      return Image.file(
        diskFile,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (context, error, stack) => _placeholderCover(),
      );
    }

    // 2. Not in cache - show placeholder and trigger background fetch
    return Consumer(
      builder: (context, ref, child) {
        final artworkProvider = _albumArtworkProvider(widget.album);
        final artworkAsync = ref.watch(artworkProvider);
        return artworkAsync.when(
          data: (file) {
            if (file != null && file.existsSync()) {
              return Image.file(
                file,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (context, error, stack) => _placeholderCover(),
              );
            }
            return _placeholderCover();
          },
          loading: () => _placeholderCover(),
          error: (error, stack) => _placeholderCover(),
        );
      },
    );
  }

  // Provider that resolves album artwork - checks disk cache, fetches in background if missing
  FutureProvider<File?> _albumArtworkProvider(AlbumModel album) {
    return FutureProvider<File?>((ref) async {
      final artworkService = ref.watch(artworkServiceProvider);
      
      // Extract albumId from the virtual path (format: 'album_123')
      final virtualPath = album.artworkPath ?? album.coverPath;
      int? albumId;
      if (virtualPath != null && virtualPath.startsWith('album_')) {
        albumId = int.tryParse(virtualPath.substring(6));
      } else if (album.id != null) {
        albumId = album.id;
      }
      
      if (albumId != null) {
        // First check if already cached on disk (async check)
        final cached = await ArtworkService.getCachedArtworkFile(albumId);
        if (cached != null) return cached;
        
        // Not cached - fetch and cache in background
        return await artworkService.fetchAndCacheArtworkForAlbum(albumId);
      }
      return null;
    });
  }

  Widget _placeholderCover() {
    return Container(
      color: AppColors.tertiary,
      child: const Icon(
        Icons.album_rounded,
        size: 80,
        color: AppColors.textSecondary,
      ),
    );
  }

  Widget _buildTrackTile(SongModel song, List<SongModel> allSongs, int index) {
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
        _playSong(song, allSongs);
      },
      onLongPress: () => _confirmRemoveSong(song),
      child: Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: isCurrentSong
              ? AppColors.primary.withValues(alpha: 0.1)
              : Colors.transparent,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: isCurrentSong
                  ? const Icon(
                      Icons.graphic_eq_rounded,
                      size: 20,
                      color: AppColors.primary,
                    )
                  : Text(
                      '${index + 1}',
                      style: AppTextStyles.caption,
                      textAlign: TextAlign.center,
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
            Text(
              _formatDuration(song.duration),
              style: AppTextStyles.caption,
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () {
                showSongMenu(
                  context,
                  ref,
                  song,
                  albumId: widget.album.id,
                  onChanged: () {
                    ref.invalidate(albumSongsProvider(widget.album.id));
                  },
                );
              },
              child: const Padding(
                padding: EdgeInsets.all(4),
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

  // =============================================
  // 🗑️ تایید حذف آهنگ از آلبوم (long-press)
  // =============================================
  Future<void> _confirmRemoveSong(SongModel song) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.tertiary,
        title: Text('حذف از آلبوم', style: AppTextStyles.headline6),
        content: Text(
          'آیا می‌خواهید «${song.title}» از این آلبوم حذف شود؟',
          style: AppTextStyles.body2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(
              'انصراف',
              style: AppTextStyles.button.copyWith(color: AppColors.natural),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'حذف',
              style: AppTextStyles.button.copyWith(color: AppColors.error),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await ref
          .read(isarServiceProvider)
          .removeSongFromAlbum(widget.album.id, song.id);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('آهنگ از آلبوم حذف شد!'),
            backgroundColor: AppColors.primary,
          ),
        );
        // Invalidate provider to refresh song list
        ref.invalidate(albumSongsProvider(widget.album.id));
      }
    } catch (e) {
      debugPrint('Error removing song from album: $e');
    }
  }

  Future<void> _playSong(SongModel song, List<SongModel> allSongs) async {
    final initialIndex = allSongs.indexWhere((s) => s.id == song.id);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const NowPlayingScreen(),
      ),
    );

    ref
        .read(playerProvider.notifier)
        .playAlbum(allSongs, initialIndex, widget.album.id);
  }

  Future<void> _playAll(List<SongModel> songs) async {
    final playerState = ref.read(playerProvider);
    final isPlayingThisAlbum = playerState.source == PlaybackSource.album &&
        playerState.sourceId == widget.album.id;

    if (isPlayingThisAlbum) {
      await ref.read(playerProvider.notifier).togglePlayPause();
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const NowPlayingScreen(),
      ),
    );

    ref.read(playerProvider.notifier).playAlbum(songs, 0, widget.album.id);
  }

  Future<void> _playShuffled(List<SongModel> songs) async {
    final shuffled = List<SongModel>.from(songs)..shuffle();

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const NowPlayingScreen(),
      ),
    );

    ref.read(playerProvider.notifier).playAlbum(shuffled, 0, widget.album.id);
    await ref.read(playerProvider.notifier).toggleShuffle();
  }

  String _formatDuration(int milliseconds) {
    final duration = Duration(milliseconds: milliseconds);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}