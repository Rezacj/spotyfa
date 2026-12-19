import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/core/utils/time_formatter.dart';
import 'package:spotyfa/data/models/album_model.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/screens/albums/add_songs_screen.dart';
import 'package:spotyfa/presentation/widgets/audio_equalizer_bars.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';
import 'package:spotyfa/presentation/widgets/song_context_modal.dart';

class AlbumDetailScreen extends ConsumerWidget {
  final int? albumId;
  final bool isFavoriteCollection;
  final String title;
  final List<Color> gradient;

  const AlbumDetailScreen({
    super.key,
    this.albumId,
    this.isFavoriteCollection = false,
    required this.title,
    required this.gradient,
  });

  Future<void> _confirmDeleteAlbum(
    BuildContext context,
    WidgetRef ref,
    AlbumModel album,
    bool isEn,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassDialog(
        title: Text(
          isEn ? 'Delete Album?' : 'حذف آلبوم',
          style: AppTextStyles.titleLarge,
        ),
        content: Text(
          isEn
              ? 'Remove "${album.name}"? Your audio files on device will not be deleted.'
              : 'آلبوم «${album.name}» حذف شود؟ فایل‌های صوتی داخل گوشی شما پاک نمی‌شوند.',
          style: AppTextStyles.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              isEn ? 'Cancel' : 'انصراف',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              isEn ? 'Delete' : 'حذف',
              style: const TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await ref.read(musicRepositoryProvider).deleteAlbum(album.id);
      ref.invalidate(albumsListProvider);
      if (!context.mounted) return;
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songsAsync = ref.watch(songsListProvider);
    final albumsAsync = ref.watch(albumsListProvider);
    final currentAudioId = ref.watch(
      playerNotifierProvider.select((s) => s.currentSong?.audioId),
    );
    final isPlaying = ref.watch(
      playerNotifierProvider.select((s) => s.isPlaying),
    );
    final playlistLength = ref.watch(
      playerNotifierProvider.select((s) => s.playlist.length),
    );
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );

    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;
    final horizontalPad = responsive.horizontalPadding;

    AlbumModel? activeAlbum;
    if (!isFavoriteCollection && albumId != null) {
      final list = albumsAsync.valueOrNull ?? const [];
      for (final item in list) {
        if (item.id == albumId) {
          activeAlbum = item;
          break;
        }
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: songsAsync.when(
        data: (allSongs) {
          final List<SongModel> albumSongs;
          if (isFavoriteCollection) {
            albumSongs = allSongs.where((s) => s.isFavorite).toList();
          } else if (activeAlbum != null) {
            final idsSet = activeAlbum.songIds.toSet();
            albumSongs = allSongs
                .where((s) => idsSet.contains(s.audioId))
                .toList();
          } else {
            albumSongs = const [];
          }

          final albumIdsSet = albumSongs.map((s) => s.audioId).toSet();
          final isPlayingThisAlbum =
              currentAudioId != null &&
              albumIdsSet.contains(currentAudioId) &&
              playlistLength == albumSongs.length;

          final expandedHeight = compact ? 250.0 : 310.0;
          final coverSize = compact ? 124.0 : 170.0;

          final scrollView = CustomScrollView(
            slivers: [
              SliverAppBar(
                expandedHeight: expandedHeight,
                pinned: true,
                backgroundColor: AppColors.surface,
                actions: [
                  if (!isFavoriteCollection && activeAlbum != null) ...[
                    IconButton(
                      icon: const Icon(Icons.add_rounded, color: Colors.white),
                      tooltip: isEn ? 'Add Songs' : 'افزودن آهنگ',
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AddSongsScreen(album: activeAlbum!),
                          ),
                        );
                      },
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: Colors.white70,
                      ),
                      tooltip: isEn ? 'Delete Album' : 'حذف آلبوم',
                      onPressed: () =>
                          _confirmDeleteAlbum(context, ref, activeAlbum!, isEn),
                    ),
                  ],
                ],
                flexibleSpace: FlexibleSpaceBar(
                  background: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: gradient,
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(height: compact ? 34 : 44),
                        Container(
                          width: coverSize,
                          height: coverSize,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(22),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black38,
                                blurRadius: 20,
                                offset: Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Icon(
                            isFavoriteCollection
                                ? Icons.favorite_rounded
                                : Icons.album_rounded,
                            size: compact ? 54 : 72,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            activeAlbum?.name ?? title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: compact
                                ? AppTextStyles.titleLarge
                                : AppTextStyles.displayMedium,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isEn
                              ? '${albumSongs.length} songs'
                              : '${albumSongs.length} آهنگ',
                          style: AppTextStyles.caption.copyWith(
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Smart Play/Pause & Shuffle Controls
              if (albumSongs.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPad,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            isEn ? 'Tracks' : 'آهنگ‌های این لیست',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.titleMedium,
                          ),
                        ),
                        Row(
                          children: [
                            if (!isFavoriteCollection && activeAlbum != null)
                              TextButton.icon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          AddSongsScreen(album: activeAlbum!),
                                    ),
                                  );
                                },
                                icon: const Icon(
                                  Icons.add_rounded,
                                  size: 18,
                                  color: AppColors.primary,
                                ),
                                label: Text(
                                  isEn ? 'Add' : 'افزودن',
                                  style: const TextStyle(
                                    color: AppColors.primary,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            IconButton(
                              icon: const Icon(
                                Icons.shuffle_rounded,
                                color: AppColors.textSecondary,
                              ),
                              tooltip: isEn ? 'Shuffle' : 'پخش تصادفی',
                              onPressed: () {
                                final shuffled = List<SongModel>.from(
                                  albumSongs,
                                )..shuffle();
                                ref
                                    .read(playerNotifierProvider.notifier)
                                    .playSong(
                                      shuffled.first,
                                      playlist: shuffled,
                                    );
                              },
                            ),
                            FloatingActionButton.small(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.black,
                              onPressed: () {
                                if (isPlayingThisAlbum) {
                                  ref
                                      .read(playerNotifierProvider.notifier)
                                      .playPause();
                                } else {
                                  ref
                                      .read(playerNotifierProvider.notifier)
                                      .playSong(
                                        albumSongs.first,
                                        playlist: albumSongs,
                                      );
                                }
                              },
                              child: Icon(
                                (isPlayingThisAlbum && isPlaying)
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 28,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

              // Track List
              if (albumSongs.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Text(
                        isFavoriteCollection
                            ? (isEn
                                  ? 'No favorite songs yet.'
                                  : 'هنوز آهنگی را به علاقه‌مندی‌ها اضافه نکرده‌اید.')
                            : (isEn
                                  ? 'This album has no songs yet. Tap + to add tracks.'
                                  : 'این آلبوم هنوز آهنگی ندارد. با دکمه + آهنگ اضافه کنید.'),
                        style: AppTextStyles.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                )
              else
                SliverFixedExtentList(
                  itemExtent: 72.0,
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final song = albumSongs[index];
                    final isCurrentSong = currentAudioId == song.audioId;

                    return RepaintBoundary(
                      child: ListTile(
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: horizontalPad,
                          vertical: 4,
                        ),
                        leading: ArtworkCache.buildArtwork(
                          song.audioId,
                          uri: song.uri,
                          title: song.title,
                          artist: song.artist,
                          quality: ArtworkQuality.thumbnail,
                          size: 46,
                          borderRadius: 8,
                        ),
                        title: Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: isCurrentSong
                                ? AppColors.primary
                                : Colors.white,
                          ),
                        ),
                        subtitle: Text(
                          '${song.artist} • ${song.album}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isCurrentSong) ...[
                              AudioEqualizerBars(isPlaying: isPlaying),
                              const SizedBox(width: 8),
                            ],
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                TimeFormatter.formatMilliseconds(song.duration),
                                style: AppTextStyles.caption,
                              ),
                            ),
                            if (!isFavoriteCollection && activeAlbum != null)
                              IconButton(
                                icon: const Icon(
                                  Icons.remove_circle_outline_rounded,
                                  size: 20,
                                  color: AppColors.textMuted,
                                ),
                                onPressed: () async {
                                  activeAlbum!.songIds = activeAlbum.songIds
                                      .where((id) => id != song.audioId)
                                      .toList();
                                  await ref
                                      .read(musicRepositoryProvider)
                                      .updateAlbum(activeAlbum);
                                  ref.invalidate(albumsListProvider);
                                },
                              ),
                          ],
                        ),
                        onTap: () {
                          ref
                              .read(playerNotifierProvider.notifier)
                              .playSong(song, playlist: albumSongs);
                        },
                        onLongPress: () {
                          SongContextModal.show(context, song);
                        },
                      ),
                    );
                  }, childCount: albumSongs.length),
                ),

              const SliverToBoxAdapter(child: SizedBox(height: 120)),
            ],
          );

          return responsive.contentMaxWidth.isInfinite
              ? scrollView
              : Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: responsive.contentMaxWidth,
                    ),
                    child: scrollView,
                  ),
                );
        },
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (_, __) => Center(
          child: Text(
            isEn
                ? 'Could not load album tracks.'
                : 'امکان بارگذاری آهنگ‌های آلبوم وجود ندارد.',
            style: AppTextStyles.bodyMedium,
          ),
        ),
      ),
    );
  }
}
