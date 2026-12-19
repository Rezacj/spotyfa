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
import 'package:spotyfa/presentation/widgets/audio_equalizer_bars.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';
import 'package:spotyfa/presentation/widgets/song_context_modal.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filteredSongs = ref.watch(filteredSongsProvider);
    final currentAudioId = ref.watch(
      playerNotifierProvider.select((s) => s.currentSong?.audioId),
    );
    final isPlaying = ref.watch(
      playerNotifierProvider.select((s) => s.isPlaying),
    );
    final query = ref.watch(searchQueryProvider);
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );

    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;
    final horizontalPad = responsive.horizontalPadding;
    final useTwoCols = responsive.songGridColumns >= 2;

    Widget buildTile(SongModel song) {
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
              const SizedBox(width: 8),
            ],
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                TimeFormatter.formatMilliseconds(song.duration),
                style: AppTextStyles.caption,
              ),
            ),
          ],
        ),
        onTap: () {
          ref
              .read(playerNotifierProvider.notifier)
              .playSong(song, playlist: filteredSongs);
        },
        onLongPress: () {
          SongContextModal.show(context, song);
        },
      );

      if (isCurrent) {
        return RepaintBoundary(
          child: GlassContainer(
            margin: EdgeInsets.symmetric(
              horizontal: useTwoCols ? 0 : (compact ? 8 : 12),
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
            horizontal: useTwoCols ? 0 : (compact ? 8 : 12),
            vertical: 3,
          ),
          child: tile,
        ),
      );
    }

    final bodyContent = SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              horizontalPad,
              compact ? 12 : 16,
              horizontalPad,
              8,
            ),
            child: Text(
              isEn ? 'Songs' : 'آهنگ‌ها',
              style: compact
                  ? AppTextStyles.titleLarge.copyWith(fontSize: 19)
                  : AppTextStyles.displayMedium,
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPad,
              vertical: 8,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: responsive.isDesktop ? 640 : double.infinity,
              ),
              child: GlassContainer(
                solidColor: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(16),
                child: TextField(
                  controller: _controller,
                  onChanged: (val) {
                    ref.read(searchQueryProvider.notifier).state = val;
                  },
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: isEn ? 'Search music...' : 'جستجوی موزیک...',
                    hintStyle: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: AppColors.textSecondary,
                    ),
                    suffixIcon: query.isNotEmpty
                        ? IconButton(
                            icon: const Icon(
                              Icons.close_rounded,
                              color: AppColors.textSecondary,
                              size: 20,
                            ),
                            onPressed: () {
                              _controller.clear();
                              ref.read(searchQueryProvider.notifier).state = '';
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: Colors.transparent,
                    contentPadding: const EdgeInsets.symmetric(
                      vertical: 14,
                      horizontal: 16,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(
                        color: AppColors.primary,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: filteredSongs.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        query.isEmpty
                            ? (isEn
                                  ? 'No songs available yet.'
                                  : 'هنوز آهنگی در کتابخانه موجود نیست.')
                            : (isEn
                                  ? 'No matching songs found.'
                                  : 'هیچ نتیجه‌ای پیدا نشد.'),
                        style: AppTextStyles.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : (useTwoCols
                      ? GridView.builder(
                          padding: EdgeInsets.fromLTRB(
                            horizontalPad,
                            4,
                            horizontalPad,
                            responsive.bottomClearance,
                          ),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                crossAxisSpacing: 14,
                                mainAxisSpacing: 4,
                                mainAxisExtent: 74,
                              ),
                          itemCount: filteredSongs.length,
                          itemBuilder: (context, index) =>
                              buildTile(filteredSongs[index]),
                        )
                      : ListView.builder(
                          padding: EdgeInsets.only(
                            bottom: responsive.bottomClearance,
                          ),
                          itemExtent: 72.0,
                          itemCount: filteredSongs.length,
                          itemBuilder: (context, index) =>
                              buildTile(filteredSongs[index]),
                        )),
          ),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: responsive.contentMaxWidth.isInfinite
          ? bodyContent
          : Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: responsive.contentMaxWidth,
                ),
                child: bodyContent,
              ),
            ),
    );
  }
}
