import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/core/utils/time_formatter.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/screens/albums/album_detail_screen.dart';
import 'package:spotyfa/presentation/widgets/add_to_playlist_sheet.dart';
import 'package:spotyfa/presentation/widgets/audio_equalizer_bars.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class HomeScreen extends ConsumerWidget {
  final VoidCallback? onOpenAlbumsTab;

  const HomeScreen({super.key, this.onOpenAlbumsTab});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songsAsync = ref.watch(songsListProvider);
    final favSongsCount =
        ref.watch(favoriteSongsProvider).valueOrNull?.length ?? 0;
    final albumsCount = ref.watch(albumsListProvider).valueOrNull?.length ?? 0;
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final userName = ref.watch(settingsProvider.select((s) => s.userName));
    final currentAudioId = ref.watch(
      playerNotifierProvider.select((s) => s.currentSong?.audioId),
    );
    final isPlaying = ref.watch(
      playerNotifierProvider.select((s) => s.isPlaying),
    );

    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;
    final horizontalPad = responsive.horizontalPadding;
    final useTwoSongColumns = responsive.songGridColumns >= 2;

    Widget buildSongTile(SongModel song, List<SongModel> allSongs) {
      final isCurrent = currentAudioId == song.audioId;

      final tile = ListTile(
        contentPadding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: 2,
        ),
        leading: ArtworkCache.buildArtwork(
          song.audioId,
          uri: song.uri,
          title: song.title,
          artist: song.artist,
          quality: ArtworkQuality.thumbnail,
          size: compact ? 44 : 48,
          borderRadius: 10,
        ),
        title: Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: compact ? 13 : 14,
            fontWeight: FontWeight.w600,
            color: isCurrent ? AppColors.primary : Colors.white,
          ),
        ),
        subtitle: Text(
          '${song.artist} • ${song.album}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isCurrent) ...[
              AudioEqualizerBars(isPlaying: isPlaying),
              const SizedBox(width: 6),
            ],
            if (!compact)
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  TimeFormatter.formatMilliseconds(song.duration),
                  style: AppTextStyles.caption,
                ),
              ),
            IconButton(
              constraints: compact
                  ? const BoxConstraints.tightFor(width: 34, height: 34)
                  : null,
              padding: compact ? EdgeInsets.zero : const EdgeInsets.all(6),
              icon: Icon(
                song.isFavorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: compact ? 18 : 20,
                color: song.isFavorite
                    ? AppColors.primary
                    : AppColors.textMuted,
              ),
              onPressed: () {
                ref
                    .read(playerNotifierProvider.notifier)
                    .toggleFavoriteForSong(song.audioId);
              },
            ),
            IconButton(
              constraints: compact
                  ? const BoxConstraints.tightFor(width: 34, height: 34)
                  : null,
              padding: compact ? EdgeInsets.zero : const EdgeInsets.all(6),
              icon: Icon(
                Icons.playlist_add_rounded,
                size: compact ? 18 : 20,
                color: AppColors.textSecondary,
              ),
              onPressed: () {
                AddToPlaylistSheet.show(context, song);
              },
            ),
          ],
        ),
        onTap: () {
          ref
              .read(playerNotifierProvider.notifier)
              .playSong(song, playlist: allSongs);
        },
      );

      if (isCurrent) {
        return RepaintBoundary(
          child: GlassContainer(
            margin: EdgeInsets.symmetric(
              horizontal: useTwoSongColumns ? 0 : (compact ? 8 : 12),
              vertical: 3,
            ),
            solidColor: AppColors.surfaceElevated,
            glassTint: AppColors.primary,
            glassOpacity: 0.14,
            borderRadius: BorderRadius.circular(12),
            borderColor: AppColors.primary.withValues(alpha: 0.35),
            child: tile,
          ),
        );
      }

      return RepaintBoundary(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: useTwoSongColumns ? 0 : (compact ? 8 : 12),
            vertical: 3,
          ),
          child: tile,
        ),
      );
    }

    final scrollView = CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalPad,
              compact ? 12 : 16,
              horizontalPad,
              12,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  userName.isNotEmpty
                      ? (isEn ? 'Hello, $userName' : 'درود، $userName!')
                      : (isEn ? 'Music Library' : 'کتابخانه موسیقی'),
                  style: compact
                      ? AppTextStyles.titleLarge.copyWith(fontSize: 19)
                      : AppTextStyles.displayMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  isEn
                      ? 'Your offline music collection'
                      : 'آهنگ‌های ذخیره‌شده در گوشی شما',
                  style: AppTextStyles.bodyMedium,
                ),
                SizedBox(height: compact ? 14 : 20),

                // 2 Featured Cards: Favorite Songs & My Playlists
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AlbumDetailScreen(
                                isFavoriteCollection: true,
                                title: isEn
                                    ? 'Favorite Songs'
                                    : 'آهنگ‌های مورد علاقه',
                                gradient: AppColors.albumGradients[1],
                              ),
                            ),
                          );
                        },
                        child: GlassContainer(
                          padding: EdgeInsets.all(compact ? 10 : 12),
                          solidColor: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          child: Row(
                            children: [
                              Container(
                                width: compact ? 36 : 44,
                                height: compact ? 36 : 44,
                                decoration: BoxDecoration(
                                  color: const Color(0xFF6B21A8),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.favorite_rounded,
                                  color: Colors.white,
                                  size: compact ? 20 : 24,
                                ),
                              ),
                              SizedBox(width: compact ? 8 : 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isEn
                                          ? 'Favorite Songs'
                                          : 'آهنگ‌های مورد علاقه',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.titleMedium.copyWith(
                                        fontSize: compact ? 12 : 13,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isEn
                                          ? '$favSongsCount tracks'
                                          : '$favSongsCount آهنگ',
                                      style: AppTextStyles.caption,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: compact ? 8 : 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: onOpenAlbumsTab,
                        child: GlassContainer(
                          padding: EdgeInsets.all(compact ? 10 : 12),
                          solidColor: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(14),
                          child: Row(
                            children: [
                              Container(
                                width: compact ? 36 : 44,
                                height: compact ? 36 : 44,
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.library_music_rounded,
                                  color: Colors.black,
                                  size: compact ? 20 : 24,
                                ),
                              ),
                              SizedBox(width: compact ? 8 : 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isEn ? 'My Playlists' : 'پلی‌لیست‌های من',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.titleMedium.copyWith(
                                        fontSize: compact ? 12 : 13,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      isEn
                                          ? '$albumsCount albums'
                                          : '$albumsCount آلبوم',
                                      style: AppTextStyles.caption,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: compact ? 16 : 22),

                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        isEn ? 'All Songs' : 'تمام آهنگ‌ها',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.titleLarge,
                      ),
                    ),
                    if ((songsAsync.valueOrNull ?? []).isNotEmpty)
                      TextButton.icon(
                        onPressed: () {
                          final songs = songsAsync.valueOrNull ?? [];
                          if (songs.isNotEmpty) {
                            ref
                                .read(playerNotifierProvider.notifier)
                                .playSong(songs.first, playlist: songs);
                          }
                        },
                        icon: const Icon(
                          Icons.play_arrow_rounded,
                          color: AppColors.primary,
                          size: 20,
                        ),
                        label: Text(
                          isEn ? 'Play All' : 'پخش همه',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),

        // Songs List / Responsive Grid
        songsAsync.when(
          data: (songs) {
            if (songs.isEmpty) {
              return SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.music_off_rounded,
                          size: 48,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isEn
                              ? 'No songs found on your device yet.'
                              : 'هنوز آهنگی در کتابخانه شما نیست.',
                          style: AppTextStyles.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          isEn
                              ? 'Use Settings to rescan or import audio files.'
                              : 'از بخش تنظیمات می‌توانید حافظه را اسکن کنید یا فایل صوتی اضافه کنید.',
                          style: AppTextStyles.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            if (useTwoSongColumns) {
              return SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPad),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 4,
                    mainAxisExtent: 74,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => buildSongTile(songs[index], songs),
                    childCount: songs.length,
                  ),
                ),
              );
            }

            return SliverFixedExtentList(
              itemExtent: 72.0,
              delegate: SliverChildBuilderDelegate(
                (context, index) => buildSongTile(songs[index], songs),
                childCount: songs.length,
              ),
            );
          },
          loading: () => const SliverFillRemaining(
            child: Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            ),
          ),
          error: (_, __) => SliverFillRemaining(
            child: Center(
              child: Text(
                isEn
                    ? 'Could not load your music library.'
                    : 'امکان بارگذاری آهنگ‌ها وجود ندارد.',
                style: AppTextStyles.bodyMedium,
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: responsive.bottomClearance)),
      ],
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: responsive.contentMaxWidth.isInfinite
          ? scrollView
          : Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: responsive.contentMaxWidth,
                ),
                child: scrollView,
              ),
            ),
    );
  }
}
