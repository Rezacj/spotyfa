import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:just_audio/just_audio.dart';
import 'package:spotyfa/core/audio/lyrics_service.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/core/utils/time_formatter.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/screens/equalizer/equalizer_screen.dart';
import 'package:spotyfa/presentation/screens/player/story_share_screen.dart';
import 'package:spotyfa/presentation/widgets/add_to_playlist_sheet.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key});

  static const String _playSvg = '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M8 5.5V18.5L18.5 12L8 5.5Z" fill="black"/>
</svg>
''';

  static const String _pauseSvg = '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <rect x="6.5" y="5.5" width="4" height="13" rx="1.2" fill="black"/>
  <rect x="13.5" y="5.5" width="4" height="13" rx="1.2" fill="black"/>
</svg>
''';

  // Bar on left + triangle pointing LEFT (<): Previous track visually |<
  static const String _previousSvg = '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <rect x="5" y="5.5" width="2.4" height="13" rx="1.2" fill="white"/>
  <path d="M18.5 6.2V17.8C18.5 18.4 17.8 18.8 17.3 18.4L9.2 12.6C8.8 12.3 8.8 11.7 9.2 11.4L17.3 5.6C17.8 5.2 18.5 5.6 18.5 6.2Z" fill="white"/>
</svg>
''';

  // Triangle pointing RIGHT (>) + bar on right: Next track visually >|
  static const String _nextSvg = '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M5.5 6.2V17.8C5.5 18.4 6.2 18.8 6.7 18.4L14.8 12.6C15.2 12.3 15.2 11.7 14.8 11.4L6.7 5.6C6.2 5.2 5.5 5.6 5.5 6.2Z" fill="white"/>
  <rect x="16.6" y="5.5" width="2.4" height="13" rx="1.2" fill="white"/>
</svg>
''';

  void _showSleepTimerSheet(BuildContext context, WidgetRef ref, bool isEn) {
    final activeMinutes = ref.read(settingsProvider).sleepTimerMinutes;
    showGlassModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isEn ? 'Sleep Timer' : 'تایمر خواب',
                style: AppTextStyles.titleLarge,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [null, 15, 30, 45, 60].map((mins) {
                  final selected = activeMinutes == mins;
                  return ChoiceChip(
                    label: Text(
                      mins == null
                          ? (isEn ? 'Off' : 'خاموش')
                          : (isEn ? '$mins min' : '$mins دقیقه'),
                    ),
                    selected: selected,
                    selectedColor: AppColors.primary,
                    backgroundColor: AppColors.surfaceElevated,
                    labelStyle: TextStyle(
                      color: selected ? Colors.black : AppColors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) {
                      ref
                          .read(playerNotifierProvider.notifier)
                          .setSleepTimer(mins);
                      Navigator.of(ctx).pop();
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLyricsSheet(
    BuildContext context,
    SongModel song,
    SongLyrics lyrics,
    bool isEn,
  ) {
    showGlassModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) =>
          _LyricsSheetContent(song: song, lyrics: lyrics, isEn: isEn),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(playerNotifierProvider.select((s) => s.currentSong));
    final isPlaying = ref.watch(
      playerNotifierProvider.select((s) => s.isPlaying),
    );
    final isShuffle = ref.watch(
      playerNotifierProvider.select((s) => s.isShuffle),
    );
    final loopMode = ref.watch(
      playerNotifierProvider.select((s) => s.loopMode),
    );
    final sleepRemaining = ref.watch(
      playerNotifierProvider.select((s) => s.sleepRemaining),
    );
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final eqActive = ref.watch(
      settingsProvider.select((s) => s.bassEnabled || s.vocalClarityEnabled),
    );

    if (song == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        body: Center(
          child: Text(
            isEn ? 'No song is currently playing' : 'هیچ آهنگی در حال پخش نیست',
            style: AppTextStyles.bodyMedium,
          ),
        ),
      );
    }

    final lyricsAsync = ref.watch(songLyricsProvider(song));
    final SongLyrics? availableLyrics = lyricsAsync.maybeWhen(
      data: (data) => (data != null && !data.isEmpty) ? data : null,
      orElse: () => null,
    );
    final hasLyrics = availableLyrics != null;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
          tooltip: isEn ? 'Close' : 'بستن',
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Column(
          children: [
            Text(
              isEn ? 'Now Playing' : 'در حال پخش',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            Text(
              song.album,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.titleMedium,
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('now_playing_story_button'),
            icon: const Icon(
              Icons.auto_awesome_rounded,
              color: Colors.white,
              size: 22,
            ),
            tooltip: isEn ? 'Share Instagram Story' : 'ساخت استوری اینستاگرام',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => StoryShareScreen(initialSong: song),
                ),
              );
            },
          ),
          IconButton(
            key: const ValueKey('now_playing_eq_top_button'),
            icon: Icon(
              Icons.equalizer_rounded,
              color: eqActive ? AppColors.primary : Colors.white,
              size: 23,
            ),
            tooltip: isEn ? 'Equalizer Settings' : 'تنظیمات اکولایزر',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const EqualizerScreen()),
              );
            },
          ),
          IconButton(
            icon: Icon(
              song.isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: song.isFavorite ? AppColors.primary : Colors.white,
            ),
            tooltip: isEn ? 'Favorite' : 'علاقه‌مندی',
            onPressed: () {
              ref
                  .read(playerNotifierProvider.notifier)
                  .toggleFavoriteForSong(song.audioId);
            },
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final responsive = ResponsiveLayout.fromConstraints(constraints);

            Widget buildArtworkWidget(double size) {
              return AnimatedSwitcher(
                duration: const Duration(milliseconds: 350),
                transitionBuilder: (child, animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.94, end: 1.0).animate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                        ),
                      ),
                      child: child,
                    ),
                  );
                },
                child: Container(
                  key: ValueKey('artwork_high_${song.audioId}'),
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black54,
                        blurRadius: 28,
                        offset: Offset(0, 12),
                      ),
                    ],
                  ),
                  child: ArtworkCache.buildArtwork(
                    song.audioId,
                    uri: song.uri,
                    title: song.title,
                    artist: song.artist,
                    size: size,
                    borderRadius: 24,
                    quality: ArtworkQuality.highRes,
                  ),
                ),
              );
            }

            Widget buildMetadata({bool center = true}) {
              return Column(
                crossAxisAlignment: center
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: responsive.isSmallPhone
                        ? AppTextStyles.titleLarge.copyWith(fontSize: 19)
                        : AppTextStyles.displayMedium,
                    textAlign: center ? TextAlign.center : TextAlign.start,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodyLarge.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: responsive.isSmallPhone ? 13 : null,
                    ),
                    textAlign: center ? TextAlign.center : TextAlign.start,
                  ),
                ],
              );
            }

            Widget buildTransportControls() {
              final playButtonSize = responsive.isSmallPhone ? 58.0 : 70.0;
              final playIconSize = responsive.isSmallPhone ? 27.0 : 32.0;
              final skipIconSize = responsive.isSmallPhone ? 28.0 : 32.0;
              final secondaryIconSize = responsive.isSmallPhone ? 21.0 : 25.0;

              return Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.shuffle_rounded,
                        color: isShuffle
                            ? AppColors.primary
                            : AppColors.textMuted,
                        size: secondaryIconSize,
                      ),
                      tooltip: isEn ? 'Shuffle' : 'پخش تصادفی',
                      onPressed: () => ref
                          .read(playerNotifierProvider.notifier)
                          .toggleShuffle(),
                    ),
                    IconButton(
                      key: const ValueKey('previous_track_button'),
                      iconSize: skipIconSize + 4,
                      tooltip: isEn ? 'Previous Track' : 'آهنگ قبلی',
                      onPressed: () =>
                          ref.read(playerNotifierProvider.notifier).previous(),
                      icon: SvgPicture.string(
                        _previousSvg,
                        width: skipIconSize,
                        height: skipIconSize,
                      ),
                    ),
                    GestureDetector(
                      onTap: () =>
                          ref.read(playerNotifierProvider.notifier).playPause(),
                      child: Container(
                        width: playButtonSize,
                        height: playButtonSize,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.45),
                              blurRadius: 22,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Center(
                          child: SvgPicture.string(
                            isPlaying ? _pauseSvg : _playSvg,
                            width: playIconSize,
                            height: playIconSize,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('next_track_button'),
                      iconSize: skipIconSize + 4,
                      tooltip: isEn ? 'Next Track' : 'آهنگ بعدی',
                      onPressed: () =>
                          ref.read(playerNotifierProvider.notifier).next(),
                      icon: SvgPicture.string(
                        _nextSvg,
                        width: skipIconSize,
                        height: skipIconSize,
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        loopMode == LoopMode.one
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                        color: loopMode != LoopMode.off
                            ? AppColors.primary
                            : AppColors.textMuted,
                        size: secondaryIconSize,
                      ),
                      tooltip: isEn ? 'Repeat' : 'تکرار',
                      onPressed: () => ref
                          .read(playerNotifierProvider.notifier)
                          .toggleLoopMode(),
                    ),
                  ],
                ),
              );
            }

            Widget buildAuxBar() {
              return GlassContainer(
                solidColor: AppColors.surface,
                glassOpacity: 0.62,
                borderRadius: BorderRadius.circular(18),
                padding: EdgeInsets.symmetric(
                  vertical: responsive.isSmallPhone ? 4 : 6,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    Expanded(
                      child: _auxButton(
                        icon: Icons.playlist_add_rounded,
                        label: isEn ? 'Playlist' : 'پلی‌لیست',
                        compact: responsive.isSmallPhone,
                        onTap: () => AddToPlaylistSheet.show(context, song),
                      ),
                    ),
                    Expanded(
                      child: _auxButton(
                        icon: Icons.equalizer_rounded,
                        label: isEn ? 'Equalizer' : 'اکولایزر',
                        active: eqActive,
                        compact: responsive.isSmallPhone,
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const EqualizerScreen(),
                            ),
                          );
                        },
                      ),
                    ),
                    Expanded(
                      child: _auxButton(
                        buttonKey: const ValueKey('now_playing_lyrics_button'),
                        icon: Icons.lyrics_outlined,
                        label: isEn ? 'Lyrics' : 'متن آهنگ',
                        enabled: hasLyrics,
                        tooltip: hasLyrics
                            ? (isEn ? 'View Lyrics' : 'نمایش متن آهنگ')
                            : (isEn
                                  ? 'Lyrics unavailable'
                                  : 'متن آهنگ موجود نیست'),
                        compact: responsive.isSmallPhone,
                        onTap: hasLyrics
                            ? () => _showLyricsSheet(
                                context,
                                song,
                                availableLyrics,
                                isEn,
                              )
                            : null,
                      ),
                    ),
                    Expanded(
                      child: _auxButton(
                        icon: Icons.bedtime_outlined,
                        label: sleepRemaining != null
                            ? (isEn
                                  ? '${sleepRemaining.inMinutes + 1}m'
                                  : '${sleepRemaining.inMinutes + 1}د')
                            : (isEn ? 'Timer' : 'تایمر'),
                        active: sleepRemaining != null,
                        compact: responsive.isSmallPhone,
                        onTap: () => _showSleepTimerSheet(context, ref, isEn),
                      ),
                    ),
                  ],
                ),
              );
            }

            if (responsive.useSplitDetailLayout) {
              final artworkSize = (constraints.maxHeight * 0.56)
                  .clamp(220.0, 380.0)
                  .clamp(
                    220.0,
                    (constraints.maxWidth * 0.36).clamp(220.0, 380.0),
                  );

              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: responsive.horizontalPadding,
                      vertical: 20,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: Center(child: buildArtworkWidget(artworkSize)),
                        ),
                        const SizedBox(width: 36),
                        Expanded(
                          flex: 6,
                          child: SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  buildMetadata(center: false),
                                  const SizedBox(height: 28),
                                  _NowPlayingSeekSection(song: song),
                                  const SizedBox(height: 22),
                                  buildTransportControls(),
                                  const SizedBox(height: 26),
                                  buildAuxBar(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            // Mobile & Portrait Tablet Layout
            final availableHeight = (constraints.maxHeight - 16).clamp(
              320.0,
              2000.0,
            );
            final maxWidthArt = (constraints.maxWidth - 40).clamp(112.0, 310.0);
            final artworkSize =
                (availableHeight - (responsive.isSmallPhone ? 245 : 285))
                    .clamp(116.0, 300.0)
                    .clamp(116.0, maxWidthArt);

            return SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: responsive.isSmallPhone ? 16 : 24,
                        vertical: responsive.isSmallPhone ? 8 : 12,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          Center(child: buildArtworkWidget(artworkSize)),
                          SizedBox(height: responsive.isSmallPhone ? 10 : 14),
                          buildMetadata(center: true),
                          SizedBox(height: responsive.isSmallPhone ? 8 : 12),
                          _NowPlayingSeekSection(song: song),
                          SizedBox(height: responsive.isSmallPhone ? 4 : 8),
                          buildTransportControls(),
                          SizedBox(height: responsive.isSmallPhone ? 10 : 14),
                          buildAuxBar(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _auxButton({
    Key? buttonKey,
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool active = false,
    bool enabled = true,
    bool compact = false,
    String? tooltip,
  }) {
    final Color color;
    if (!enabled || onTap == null) {
      color = AppColors.textMuted.withValues(alpha: 0.42);
    } else if (active) {
      color = AppColors.primary;
    } else {
      color = AppColors.textSecondary;
    }

    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 4 : 8,
        vertical: compact ? 5 : 6,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: compact ? 19 : 21),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AppTextStyles.caption.copyWith(
              fontSize: compact ? 10 : 11,
              color: color,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );

    final widget = InkWell(
      key: buttonKey,
      borderRadius: BorderRadius.circular(12),
      onTap: (enabled && onTap != null) ? onTap : null,
      child: Semantics(
        button: true,
        enabled: enabled && onTap != null,
        label: tooltip ?? label,
        child: content,
      ),
    );

    if (tooltip != null && tooltip.isNotEmpty) {
      return Tooltip(message: tooltip, child: widget);
    }
    return widget;
  }
}

/// Isolated seek slider + position labels so 200ms position ticks do NOT
/// rebuild artwork, metadata, transport controls, or lyrics state.
class _NowPlayingSeekSection extends ConsumerWidget {
  final SongModel song;

  const _NowPlayingSeekSection({required this.song});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(
      playerNotifierProvider.select((s) => s.position),
    );
    final duration = ref.watch(
      playerNotifierProvider.select((s) => s.duration),
    );

    final maxDurationMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : (song.duration > 0 ? song.duration : 1);
    final clampedPositionMs = position.inMilliseconds
        .clamp(0, maxDurationMs)
        .toDouble();

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          Slider(
            value: clampedPositionMs,
            max: maxDurationMs.toDouble(),
            onChanged: (val) {
              unawaited(
                ref
                    .read(playerNotifierProvider.notifier)
                    .seek(Duration(milliseconds: val.round())),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  TimeFormatter.formatDuration(position),
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                Text(
                  TimeFormatter.formatMilliseconds(maxDurationMs),
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LyricsSheetContent extends ConsumerWidget {
  final SongModel song;
  final SongLyrics lyrics;
  final bool isEn;

  const _LyricsSheetContent({
    required this.song,
    required this.lyrics,
    required this.isEn,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = lyrics.isSynced
        ? ref.watch(playerNotifierProvider.select((s) => s.position))
        : Duration.zero;
    final activeIndex = lyrics.isSynced ? lyrics.activeLineIndex(position) : -1;

    return SafeArea(
      child: DraggableScrollableSheet(
        initialChildSize: 0.68,
        minChildSize: 0.42,
        maxChildSize: 0.92,
        expand: false,
        builder: (context, scrollController) {
          return Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textMuted.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                child: Row(
                  children: [
                    const Icon(
                      Icons.lyrics_rounded,
                      color: AppColors.primary,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.titleMedium,
                          ),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.textSecondary,
                      ),
                      tooltip: isEn ? 'Close' : 'بستن',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 16,
                  ),
                  itemCount: lyrics.lines.length,
                  itemBuilder: (context, index) {
                    final line = lyrics.lines[index];
                    final isActive = index == activeIndex;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: line.timestamp != null
                            ? () => ref
                                  .read(playerNotifierProvider.notifier)
                                  .seek(line.timestamp!)
                            : null,
                        child: Text(
                          line.text,
                          textAlign: TextAlign.center,
                          style: AppTextStyles.bodyLarge.copyWith(
                            fontSize: isActive ? 17 : 15,
                            height: 1.55,
                            fontWeight: isActive
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isActive
                                ? AppColors.primary
                                : (lyrics.isSynced && index < activeIndex
                                      ? AppColors.textSecondary
                                      : Colors.white),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
