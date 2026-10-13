import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../data/datasources/local/isar_service.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/song_model.dart';
import '../../providers/player_providers.dart';
import '../../widgets/song_menu.dart';
import '../player/now_playing_screen.dart';
import 'add_songs_screen.dart';

class AlbumDetailScreen extends ConsumerStatefulWidget {
  final AlbumModel album;

  const AlbumDetailScreen({super.key, required this.album});

  @override
  ConsumerState<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends ConsumerState<AlbumDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  bool _showStickyTitle = false;
  Future<List<SongModel>>? _songsFuture;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadSongs();
  }

  // =============================================
  // 🔄 بارگذاری آهنگ‌های آلبوم - برای رفرش بعد از تغییر
  // =============================================
  void _loadSongs() {
    setState(() {
      _songsFuture = ref.read(isarServiceProvider).getAlbumSongs(widget.album.id);
    });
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
    return Scaffold(
      backgroundColor: AppColors.secondary,
      body: FutureBuilder(
        future: _songsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            );
          }

          final songs = snapshot.data ?? [];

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
                              color: Colors.black.withOpacity(0.5),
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
                      style: AppTextStyles.headline2,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${songs.length} آهنگ',
                      style: AppTextStyles.caption,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    // =============================================
                    // دکمه‌ها
                    // =============================================
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Row(
                        children: [
                          IconButton(
                            onPressed: songs.isEmpty
                                ? null
                                : () {
                                    _playShuffled(songs);
                                  },
                            icon: const Icon(
                              Icons.shuffle_rounded,
                              size: 24,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const Spacer(),
                          // دکمه Play - Consumer جدا
                          Consumer(
                            builder: (context, ref, child) {
                              final isPlayingThisAlbum = ref.watch(
                                playerProvider.select(
                                  (state) =>
                                      state.isPlaying &&
                                      state.source == PlaybackSource.album &&
                                      state.sourceId == widget.album.id,
                                ),
                              );

                              return GestureDetector(
                                onTap: songs.isEmpty
                                    ? null
                                    : () {
                                        _playAll(songs);
                                      },
                                child: Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: songs.isEmpty
                                        ? null
                                        : [
                                            BoxShadow(
                                              color: AppColors.primary
                                                  .withOpacity(0.3),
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
                                          isPlayingThisAlbum
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded,
                                          size: 36,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) =>
                                      AddSongsScreen(album: widget.album),
                                ),
                              );
                            },
                            icon: const Icon(
                              Icons.add_rounded,
                              size: 24,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (songs.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) =>
                                    AddSongsScreen(album: widget.album),
                              ),
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            side: const BorderSide(
                              color: AppColors.primary,
                              width: 1,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 12,
                            ),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 20),
                          label: Text(
                            'افزودن آهنگ',
                            style: AppTextStyles.button.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
              // =============================================
              // لیست آهنگ‌ها
              // =============================================
              if (songs.isEmpty)
                const SliverToBoxAdapter(
                  child: Center(
                    child: Text('هنوز آهنگی در این آلبوم نیست!'),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: songs.length,
                  itemBuilder: (context, index) {
                    return _buildTrackTile(songs[index], songs, index);
                  },
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 100)),
            ],
          );
        },
      ),
    );
  }

  Widget _buildAlbumCover() {
    if (widget.album.coverPath != null && widget.album.coverPath!.isNotEmpty) {
      final file = File(widget.album.coverPath!);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (context, error, stack) => _placeholderCover(),
        );
      }
    }
    return _placeholderCover();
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
    final currentSongId = ref.watch(
      playerProvider.select((state) => state.currentSong?.id),
    );
    final isCurrentSong = currentSongId == song.id;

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
              ? AppColors.primary.withOpacity(0.1)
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
                  onChanged: _loadSongs,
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
        _loadSongs();
      }
    } catch (e) {
      debugPrint('Error removing song from album: $e');
    }
  }

  Future<void> _playSong(SongModel song, List<SongModel> allSongs) async {
    final initialIndex = allSongs.indexWhere((s) => s.id == song.id);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => NowPlayingScreen(
          song: song,
          allSongs: allSongs,
        ),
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
        builder: (context) => NowPlayingScreen(
          song: songs.first,
          allSongs: songs,
        ),
      ),
    );

    ref.read(playerProvider.notifier).playAlbum(songs, 0, widget.album.id);
  }

  Future<void> _playShuffled(List<SongModel> songs) async {
    final shuffled = List<SongModel>.from(songs)..shuffle();

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => NowPlayingScreen(
          song: shuffled.first,
          allSongs: shuffled,
        ),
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
