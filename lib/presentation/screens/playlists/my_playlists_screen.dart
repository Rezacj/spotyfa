import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/artwork_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/artwork_resolver.dart';
import '../../../data/datasources/local/isar_service.dart';
import '../../../data/models/playlist_model.dart';
import '../../../data/models/song_model.dart';
import '../../providers/music_providers.dart';
import '../../providers/player_providers.dart';
import '../player/now_playing_screen.dart';
import '../../widgets/song_menu.dart';

class MyPlaylistsScreen extends ConsumerStatefulWidget {
  const MyPlaylistsScreen({super.key});

  @override
  ConsumerState<MyPlaylistsScreen> createState() => _MyPlaylistsScreenState();
}

class _MyPlaylistsScreenState extends ConsumerState<MyPlaylistsScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playlistsAsync = ref.watch(allPlaylistsProvider);

    return playlistsAsync.when(
      data: (playlists) {
        return _buildContent(playlists, _searchController.text);
      },
      loading: () => const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      ),
      error: (error, stack) => Center(
        child: Text('خطا: $error'),
      ),
    );
  }

  Widget _buildContent(List<PlaylistModel> playlists, String searchQuery) {
    final filteredPlaylists = searchQuery.isEmpty
        ? playlists
        : playlists.where((p) => p.name.toLowerCase().contains(searchQuery.toLowerCase())).toList();

    return ListView(
      padding: const EdgeInsets.only(
        top: 48,
        left: 16,
        right: 16,
        bottom: 180,
      ),
      children: [
        // Search + Add
        Row(
          children: [
            Expanded(
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.tertiary,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: TextField(
                  controller: _searchController,
                  style: AppTextStyles.body2,
                  decoration: InputDecoration(
                    hintText: 'جستجوی پلی‌لیست‌ها...',
                    hintStyle: AppTextStyles.body2Secondary,
                    border: InputBorder.none,
                    isDense: true,
                  ),
                  onChanged: (value) {
                    setState(() {});
                  },
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () {
                _showCreatePlaylistDialog();
              },
              child: Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.add_rounded,
                  size: 20,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'پلی‌لیست‌های من (${filteredPlaylists.length})',
          style: AppTextStyles.headline4,
        ),
        const SizedBox(height: 16),
        if (filteredPlaylists.isEmpty)
          const EmptyPlaylistsState()
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: 0.8,
            ),
            itemCount: filteredPlaylists.length,
            itemBuilder: (context, index) {
              return _buildPlaylistCard(filteredPlaylists[index]);
            },
          ),
      ],
    );
  }

  Widget _buildPlaylistCard(PlaylistModel playlist) {
    return GestureDetector(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => PlaylistDetailScreen(playlist: playlist),
          ),
        );
      },
      onLongPress: () {
        _showPlaylistOptions(playlist);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: AppColors.tertiary,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _buildPlaylistCover(playlist),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            playlist.name,
            style: AppTextStyles.songTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          Text(
            '${playlist.songCount} آهنگ',
            style: AppTextStyles.caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylistCover(PlaylistModel playlist) {
    // If playlist has a custom cover
    if (playlist.coverPath != null && playlist.coverPath!.isNotEmpty) {
      final file = File(playlist.coverPath!);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stack) => _playlistPlaceholder(playlist),
        );
      }
    }
    
    // Show a collage of first 4 song artworks
    return _buildSongCollage(playlist);
  }

  Widget _buildSongCollage(PlaylistModel playlist) {
    final songs = playlist.songs.toList();
    if (songs.isEmpty) {
      return _playlistPlaceholder(playlist);
    }

    // Take first 4 songs with artwork
    final songsWithArt = songs
        .where((s) => s.albumId != null)
        .take(4)
        .toList();

    if (songsWithArt.isEmpty) {
      return _playlistPlaceholder(playlist);
    }

    if (songsWithArt.length == 1) {
      return _buildSingleCover(songsWithArt.first);
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        if (songsWithArt.length > 0)
          Positioned(
            left: 0,
            top: 0,
            right: songsWithArt.length > 1 ? null : 0,
            bottom: songsWithArt.length > 2 ? null : 0,
            child: _buildSingleCover(songsWithArt[0]),
          ),
        if (songsWithArt.length > 1)
          Positioned(
            left: songsWithArt.length > 1 ? null : 0,
            top: 0,
            right: 0,
            bottom: songsWithArt.length > 2 ? null : 0,
            child: _buildSingleCover(songsWithArt[1]),
          ),
        if (songsWithArt.length > 2)
          Positioned(
            left: 0,
            top: songsWithArt.length > 2 ? null : 0,
            right: songsWithArt.length > 3 ? null : 0,
            bottom: 0,
            child: _buildSingleCover(songsWithArt[2]),
          ),
        if (songsWithArt.length > 3)
          Positioned(
            left: songsWithArt.length > 3 ? null : 0,
            top: songsWithArt.length > 3 ? null : 0,
            right: 0,
            bottom: 0,
            child: _buildSingleCover(songsWithArt[3]),
          ),
        // Overlay with playlist icon
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.black.withOpacity(0.7),
              ],
            ),
          ),
        ),
        Center(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(
              Icons.queue_music_rounded,
              size: 24,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSingleCover(SongModel song) {
    // Check disk cache first (sync - fast)
    final diskFile = resolveArtworkFileSync(song);
    if (diskFile != null && diskFile.existsSync()) {
      return Image.file(
        diskFile,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => _placeholder(),
      );
    }

    // Show placeholder
    return _placeholder();
  }

  Widget _placeholder() {
    return Container(
      color: AppColors.tertiary,
      child: const Icon(
        Icons.music_note_rounded,
        size: 48,
        color: AppColors.textSecondary,
      ),
    );
  }

  Widget _playlistPlaceholder(PlaylistModel playlist) {
    return Container(
      color: AppColors.tertiary,
      child: const Center(
        child: Icon(
          Icons.queue_music_rounded,
          size: 48,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  void _showCreatePlaylistDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.tertiary,
        title: Text('ایجاد پلی‌لیست جدید', style: AppTextStyles.headline4),
        content: TextField(
          controller: controller,
          style: AppTextStyles.body2,
          decoration: InputDecoration(
            hintText: 'نام پلی‌لیست',
            hintStyle: AppTextStyles.body2Secondary,
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.primary.withOpacity(0.5)),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.primary),
            ),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('انصراف', style: AppTextStyles.button.copyWith(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                Navigator.pop(context);
                await _createPlaylist(name);
              }
            },
            child: Text('ایجاد', style: AppTextStyles.button.copyWith(color: AppColors.primary)),
          ),
        ],
      ),
    );
  }

  Future<void> _createPlaylist(String name) async {
    final isarService = ref.read(isarServiceProvider);
    final playlist = PlaylistModel()
      ..name = name
      ..createdAt = DateTime.now()
      ..updatedAt = DateTime.now();
    
    await isarService.savePlaylist(playlist);
    ref.invalidate(allPlaylistsProvider);
  }

  void _showPlaylistOptions(PlaylistModel playlist) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.tertiary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.textSecondary.withOpacity(0.3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.play_arrow_rounded, color: AppColors.primary),
            title: Text('پخش پلی‌لیست', style: AppTextStyles.body1),
            onTap: () {
              Navigator.pop(context);
              _playPlaylist(playlist);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_rounded, color: AppColors.textSecondary),
            title: Text('تغییر نام', style: AppTextStyles.body1),
            onTap: () {
              Navigator.pop(context);
              _showRenamePlaylistDialog(playlist);
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_rounded, color: AppColors.error),
            title: Text('حذف پلی‌لیست', style: AppTextStyles.body1.copyWith(color: AppColors.error)),
            onTap: () {
              Navigator.pop(context);
              _showDeletePlaylistConfirmation(playlist);
            },
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  void _showRenamePlaylistDialog(PlaylistModel playlist) {
    final controller = TextEditingController(text: playlist.name);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.tertiary,
        title: Text('تغییر نام', style: AppTextStyles.headline4),
        content: TextField(
          controller: controller,
          style: AppTextStyles.body2,
          decoration: InputDecoration(
            hintText: 'نام جدید',
            hintStyle: AppTextStyles.body2Secondary,
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.primary.withOpacity(0.5)),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.primary),
            ),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('انصراف', style: AppTextStyles.button.copyWith(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isNotEmpty && name != playlist.name) {
                Navigator.pop(context);
                await _renamePlaylist(playlist, name);
              }
            },
            child: Text('ذخیره', style: AppTextStyles.button.copyWith(color: AppColors.primary)),
          ),
        ],
      ),
    );
  }

  Future<void> _renamePlaylist(PlaylistModel playlist, String newName) async {
    final isarService = ref.read(isarServiceProvider);
    playlist.name = newName;
    playlist.updatedAt = DateTime.now();
    await isarService.savePlaylist(playlist);
    ref.invalidate(allPlaylistsProvider);
  }

  void _showDeletePlaylistConfirmation(PlaylistModel playlist) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.tertiary,
        title: Text('حذف پلی‌لیست', style: AppTextStyles.headline4),
        content: Text(
          'آیا از حذف "${playlist.name}" مطمئن هستید؟',
          style: AppTextStyles.body2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('انصراف', style: AppTextStyles.button.copyWith(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              await _deletePlaylist(playlist);
            },
            child: Text('حذف', style: AppTextStyles.button.copyWith(color: AppColors.error)),
          ),
        ],
      ),
    );
  }

  Future<void> _deletePlaylist(PlaylistModel playlist) async {
    final isarService = ref.read(isarServiceProvider);
    await isarService.deletePlaylist(playlist.id);
    ref.invalidate(allPlaylistsProvider);
  }

  Future<void> _playPlaylist(PlaylistModel playlist) async {
    final songs = await ref.read(playlistSongsProvider(playlist.id).future);
    if (songs.isEmpty) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const NowPlayingScreen(),
      ),
    );

    ref.read(playerProvider.notifier).playPlaylist(songs, 0, playlist.id);
  }
}

class PlaylistDetailScreen extends ConsumerStatefulWidget {
  final PlaylistModel playlist;

  const PlaylistDetailScreen({super.key, required this.playlist});

  @override
  ConsumerState<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playlistSongsAsync = ref.watch(playlistSongsProvider(widget.playlist.id));

    return Scaffold(
      backgroundColor: AppColors.secondary,
      body: playlistSongsAsync.when(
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
    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        // Playlist Header with Artwork
        SliverAppBar(
          expandedHeight: 300,
          pinned: true,
          stretch: true,
          backgroundColor: AppColors.tertiary,
          flexibleSpace: FlexibleSpaceBar(
            stretchModes: const [
              StretchMode.zoomBackground,
              StretchMode.blurBackground,
            ],
            background: Stack(
              fit: StackFit.expand,
              children: [
                _buildPlaylistCover(widget.playlist, songs),
                // Gradient overlay
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        AppColors.secondary,
                      ],
                    ),
                  ),
                ),
                // Playlist info at bottom
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.playlist.name,
                        style: AppTextStyles.headline2.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${songs.length} آهنگ · ${widget.playlist.totalDurationFormatted}',
                        style: AppTextStyles.body2Secondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.more_vert_rounded, color: AppColors.textPrimary),
              onPressed: () => _showPlaylistOptions(widget.playlist),
            ),
          ],
        ),
        // Songs List
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 180),
          sliver: SliverList.separated(
            itemCount: songs.length,
            separatorBuilder: (context, index) => const SizedBox(height: 4),
            itemBuilder: (context, index) => _buildSongTile(songs[index], index, songs),
          ),
        ),
      ],
    );
  }

  Widget _buildPlaylistCover(PlaylistModel playlist, List<SongModel> songs) {
    // If playlist has a custom cover
    if (playlist.coverPath != null && playlist.coverPath!.isNotEmpty) {
      final file = File(playlist.coverPath!);
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stack) => _playlistPlaceholder(),
        );
      }
    }
    
    // Show a collage of first 4 song artworks
    final songsWithArt = songs
        .where((s) => s.albumId != null)
        .take(4)
        .toList();

    if (songsWithArt.isEmpty) {
      return _playlistPlaceholder();
    }

    if (songsWithArt.length == 1) {
      return _buildSingleCover(songsWithArt.first);
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        if (songsWithArt.length > 0)
          Positioned(
            left: 0,
            top: 0,
            right: songsWithArt.length > 1 ? null : 0,
            bottom: songsWithArt.length > 2 ? null : 0,
            child: _buildSingleCover(songsWithArt[0]),
          ),
        if (songsWithArt.length > 1)
          Positioned(
            left: songsWithArt.length > 1 ? null : 0,
            top: 0,
            right: 0,
            bottom: songsWithArt.length > 2 ? null : 0,
            child: _buildSingleCover(songsWithArt[1]),
          ),
        if (songsWithArt.length > 2)
          Positioned(
            left: 0,
            top: songsWithArt.length > 2 ? null : 0,
            right: songsWithArt.length > 3 ? null : 0,
            bottom: 0,
            child: _buildSingleCover(songsWithArt[2]),
          ),
        if (songsWithArt.length > 3)
          Positioned(
            left: songsWithArt.length > 3 ? null : 0,
            top: songsWithArt.length > 3 ? null : 0,
            right: 0,
            bottom: 0,
            child: _buildSingleCover(songsWithArt[3]),
          ),
        // Dark overlay
        Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.black.withOpacity(0.7),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSingleCover(SongModel song) {
    final diskFile = resolveArtworkFileSync(song);
    if (diskFile != null && diskFile.existsSync()) {
      return Image.file(
        diskFile,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => _playlistPlaceholder(),
      );
    }
    return _playlistPlaceholder();
  }

  Widget _playlistPlaceholder() {
    return Container(
      color: AppColors.tertiary,
      child: const Center(
        child: Icon(
          Icons.queue_music_rounded,
          size: 64,
          color: AppColors.textSecondary,
        ),
      ),
    );
  }

  Widget _buildSongTile(SongModel song, int index, List<SongModel> playlistSongs) {
    final playerState = ref.watch(playerProvider);
    final currentQueue = playerState.currentQueue;
    final currentIndex = playerState.currentIndex;
    final currentSong = playerState.currentSong;

    int? currentSongId;
    if (currentIndex >= 0 && currentIndex < currentQueue.length) {
      currentSongId = currentQueue[currentIndex].id;
    } else if (currentSong != null) {
      currentSongId = currentSong.id;
    }

    final isCurrentSong = currentSongId != null && currentSongId == song.id &&
        playerState.source == PlaybackSource.playlist &&
        playerState.sourceId == widget.playlist.id;

    return GestureDetector(
      onTap: () {
        _playSong(song, playlistSongs);
      },
      onLongPress: () => _showSongMenu(song),
      child: Container(
        height: 64,
        margin: const EdgeInsets.symmetric(horizontal: 4),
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
                child: _buildSongArtwork(song),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '${index + 1}',
                        style: AppTextStyles.caption.copyWith(
                          color: isCurrentSong ? AppColors.primary : AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          song.title,
                          style: AppTextStyles.songTitle.copyWith(
                            color: isCurrentSong ? AppColors.primary : AppColors.textPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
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

  Widget _buildSongArtwork(SongModel song) {
    final diskFile = resolveArtworkFileSync(song);
    if (diskFile != null && diskFile.existsSync()) {
      return Image.file(
        diskFile,
        fit: BoxFit.cover,
        cacheWidth: 96,
        gaplessPlayback: true,
        filterQuality: FilterQuality.low,
        errorBuilder: (context, error, stack) => _songPlaceholder(),
      );
    }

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
                errorBuilder: (context, error, stack) => _songPlaceholder(),
              );
            }
            return _songPlaceholder();
          },
          loading: () => _songPlaceholder(),
          error: (error, stack) => _songPlaceholder(),
        );
      },
    );
  }

  FutureProvider<File?> _songArtworkProvider(SongModel song) {
    return FutureProvider<File?>((ref) async {
      final artworkService = ref.watch(artworkServiceProvider);
      
      if (song.albumId != null) {
        final cached = await ArtworkService.getCachedArtworkFile(song.albumId!);
        if (cached != null) return cached;
        
        return await artworkService.fetchAndCacheArtworkForSong(song);
      }
      return null;
    });
  }

  Widget _songPlaceholder() {
    return Container(
      color: AppColors.tertiary,
      child: const Icon(
        Icons.music_note_rounded,
        size: 24,
        color: AppColors.textSecondary,
      ),
    );
  }

  void _showSongMenu(SongModel song) {
    showSongMenu(context, ref, song);
  }

  Future<void> _playSong(SongModel song, List<SongModel> playlistSongs) async {
    final initialIndex = playlistSongs.indexWhere((s) => s.id == song.id);
    
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const NowPlayingScreen(),
      ),
    );

    ref.read(playerProvider.notifier).playPlaylist(playlistSongs, initialIndex, widget.playlist.id);
  }

  String _formatDuration(int milliseconds) {
    final duration = Duration(milliseconds: milliseconds);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  void _showPlaylistOptions(PlaylistModel playlist) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.tertiary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.textSecondary.withOpacity(0.3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.play_arrow_rounded, color: AppColors.primary),
            title: Text('پخش پلی‌لیست', style: AppTextStyles.body1),
            onTap: () {
              Navigator.pop(context);
              _playPlaylist(playlist);
            },
          ),
          ListTile(
            leading: const Icon(Icons.edit_rounded, color: AppColors.textSecondary),
            title: Text('تغییر نام', style: AppTextStyles.body1),
            onTap: () {
              Navigator.pop(context);
              _showRenamePlaylistDialog(playlist);
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_rounded, color: AppColors.error),
            title: Text('حذف پلی‌لیست', style: AppTextStyles.body1.copyWith(color: AppColors.error)),
            onTap: () {
              Navigator.pop(context);
              _showDeletePlaylistConfirmation(playlist);
            },
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  void _showRenamePlaylistDialog(PlaylistModel playlist) {
    final controller = TextEditingController(text: playlist.name);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.tertiary,
        title: Text('تغییر نام', style: AppTextStyles.headline4),
        content: TextField(
          controller: controller,
          style: AppTextStyles.body2,
          decoration: InputDecoration(
            hintText: 'نام جدید',
            hintStyle: AppTextStyles.body2Secondary,
            enabledBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.primary.withOpacity(0.5)),
            ),
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.primary),
            ),
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('انصراف', style: AppTextStyles.button.copyWith(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isNotEmpty && name != playlist.name) {
                Navigator.pop(context);
                await _renamePlaylist(playlist, name);
              }
            },
            child: Text('ذخیره', style: AppTextStyles.button.copyWith(color: AppColors.primary)),
          ),
        ],
      ),
    );
  }

  Future<void> _renamePlaylist(PlaylistModel playlist, String newName) async {
    final isarService = ref.read(isarServiceProvider);
    playlist.name = newName;
    playlist.updatedAt = DateTime.now();
    await isarService.savePlaylist(playlist);
    ref.invalidate(allPlaylistsProvider);
  }

  void _showDeletePlaylistConfirmation(PlaylistModel playlist) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.tertiary,
        title: Text('حذف پلی‌لیست', style: AppTextStyles.headline4),
        content: Text(
          'آیا از حذف "${playlist.name}" مطمئن هستید؟',
          style: AppTextStyles.body2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('انصراف', style: AppTextStyles.button.copyWith(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              await _deletePlaylist(playlist);
            },
            child: Text('حذف', style: AppTextStyles.button.copyWith(color: AppColors.error)),
          ),
        ],
      ),
    );
  }

  Future<void> _deletePlaylist(PlaylistModel playlist) async {
    final isarService = ref.read(isarServiceProvider);
    await isarService.deletePlaylist(playlist.id);
    ref.invalidate(allPlaylistsProvider);
  }

  Future<void> _playPlaylist(PlaylistModel playlist) async {
    final songs = await ref.read(playlistSongsProvider(playlist.id).future);
    if (songs.isEmpty) return;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const NowPlayingScreen(),
      ),
    );

    ref.read(playerProvider.notifier).playPlaylist(songs, 0, playlist.id);
  }
}

class EmptyPlaylistsState extends StatelessWidget {
  const EmptyPlaylistsState({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 80),
        Container(
          width: 100,
          height: 100,
          decoration: BoxDecoration(
            color: AppColors.tertiary,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.queue_music_rounded,
            size: 48,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'هنوز پلی‌لیستی وجود ندارد',
          style: AppTextStyles.headline4,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'پلی‌لیست جدید بسازید و آهنگ‌های مورد علاقه‌تان را جمع کنید',
          style: AppTextStyles.body2Secondary,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 32),
        ElevatedButton(
          onPressed: () {
            // This will be handled by parent widget
            // We need to trigger the create dialog
            final screen = context.findAncestorStateOfType<_MyPlaylistsScreenState>();
            screen?._showCreatePlaylistDialog();
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.textPrimary,
            padding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 12,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            'ساخت پلی‌لیست',
            style: AppTextStyles.button.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}