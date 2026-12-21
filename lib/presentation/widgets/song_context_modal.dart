import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:spotyfa/core/audio/lyrics_service.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/data/models/album_model.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/screens/albums/create_album_screen.dart';
import 'package:spotyfa/presentation/screens/equalizer/equalizer_screen.dart';
import 'package:spotyfa/presentation/screens/player/now_playing_screen.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class SongContextModal extends ConsumerStatefulWidget {
  final SongModel song;

  const SongContextModal({super.key, required this.song});

  static Future<void> show(BuildContext context, SongModel song) {
    return showGlassModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SongContextModal(song: song),
    );
  }

  @override
  ConsumerState<SongContextModal> createState() => _SongContextModalState();
}

class _SongContextModalState extends ConsumerState<SongContextModal> {
  late bool _isFavorite;
  bool _playlistPickerOpen = false;
  bool _isDeleting = false;

  @override
  void initState() {
    super.initState();
    _isFavorite = widget.song.isFavorite;
  }

  Future<void> _toggleFavorite() async {
    final next = !_isFavorite;
    setState(() => _isFavorite = next);

    try {
      await ref
          .read(playerNotifierProvider.notifier)
          .toggleFavoriteForSong(widget.song.audioId);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isFavorite = !next);
      final isEn = ref.read(settingsProvider).localeCode == 'en';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not update favorites. Please try again.'
                : 'امکان به‌روزرسانی علاقه‌مندی‌ها وجود ندارد.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Future<void> _deleteSong(bool isEn) async {
    if (_isDeleting) return;
    final song = widget.song;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          title: Text(
            isEn ? 'Delete song from device?' : 'حذف آهنگ از دستگاه؟',
            style: AppTextStyles.titleMedium,
          ),
          content: Text(
            isEn
                ? 'The audio file "${song.title}" will be permanently deleted from your device storage and removed from SpotyFa. This cannot be undone.'
                : 'فایل صوتی «${song.title}» برای همیشه از حافظه دستگاه حذف می‌شود و از SpotyFa هم پاک می‌شود. این کار قابل بازگشت نیست.',
            style: AppTextStyles.bodyMedium,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                isEn ? 'Cancel' : 'انصراف',
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                isEn ? 'Delete' : 'حذف',
                style: const TextStyle(
                  color: AppColors.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _isDeleting = true);
    try {
      final outcome = await ref
          .read(musicRepositoryProvider)
          .deleteSongPhysically(song);
      if (!mounted) return;
      if (outcome == SongDeleteOutcome.deleted) {
        try {
          await ref
              .read(playerNotifierProvider.notifier)
              .removeDeletedSongFromQueue(song.audioId);
        } catch (_) {}
        ref.invalidate(songsListProvider);
        ref.invalidate(favoriteSongsProvider);
        ref.invalidate(albumsListProvider);
        ref.invalidate(artistsListProvider);
        ref.invalidate(recentlyPlayedSongsProvider);
        if (!mounted) return;
        navigator.pop();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Song deleted from device.'
                  : 'آهنگ از حافظه دستگاه حذف شد.',
            ),
          ),
        );
      } else if (outcome == SongDeleteOutcome.cancelled) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Deletion cancelled.' : 'حذف آهنگ لغو شد.',
            ),
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Could not delete the audio file. It was not removed from your library.'
                  : 'امکان حذف فایل صوتی وجود ندارد؛ آهنگ در کتابخانه باقی ماند.',
            ),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not delete the audio file. It was not removed from your library.'
                : 'امکان حذف فایل صوتی وجود ندارد؛ آهنگ در کتابخانه باقی ماند.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isDeleting = false);
    }
  }

  Future<void> _toggleAlbum(AlbumModel album, bool hasSong) async {
    final isEn = ref.read(settingsProvider).localeCode == 'en';
    final repo = ref.read(musicRepositoryProvider);

    try {
      if (hasSong) {
        final latest = await repo.getAlbum(album.id);
        if (latest != null) {
          latest.songIds = latest.songIds
              .where((id) => id != widget.song.audioId)
              .toList();
          await repo.updateAlbum(latest);
        }
      } else {
        await repo.addSongToAlbum(album.id, widget.song.audioId);
      }
      if (!mounted) return;
      ref.invalidate(albumsListProvider);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not update playlists. Please try again.'
                : 'امکان به‌روزرسانی لیست‌ها وجود ندارد.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _openCreateAlbum() {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(builder: (_) => const CreateAlbumScreen()),
    );
  }

  void _openEqualizer() {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute(builder: (_) => const EqualizerScreen()),
    );
  }

  void _openLyrics(bool isEn) {
    final navigator = Navigator.of(context);
    final overlayContext = navigator.overlay?.context;
    navigator.pop();
    if (overlayContext == null) return;
    showGlassModalBottomSheet<void>(
      context: overlayContext,
      isScrollControlled: true,
      builder: (_) => _SongLyricsSheet(song: widget.song, isEn: isEn),
    );
  }

  Future<void> _shareSong(bool isEn) async {
    final song = widget.song;
    final text = isEn
        ? 'Listening to ${song.title} by ${song.artist} on SpotyFa'
        : 'گوش دادن به ${song.title} در SpotyFa';
    try {
      await SharePlus.instance.share(
        ShareParams(title: song.title, text: text),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not share this song. Please try again.'
                : 'امکان اشتراک‌گذاری این آهنگ وجود ندارد.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  Widget _menuItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color iconColor = AppColors.textSecondary,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, color: iconColor, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: AppTextStyles.bodyLarge.copyWith(fontSize: 14),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(SongModel song, bool isEn) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          ArtworkCache.buildArtwork(
            song.audioId,
            uri: song.uri,
            title: song.title,
            artist: song.artist,
            quality: ArtworkQuality.thumbnail,
            size: 48,
            borderRadius: 12,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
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
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              shape: BoxShape.circle,
            ),
            child: IconButton(
              padding: const EdgeInsets.all(6),
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              iconSize: 20,
              tooltip: isEn ? 'Close' : 'بستن',
              icon: const Icon(
                Icons.close_rounded,
                color: AppColors.textSecondary,
              ),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylistPicker(
    AsyncValue<List<AlbumModel>> albumsAsync,
    bool isEn,
  ) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          albumsAsync.when(
            data: (albums) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: albums.map((album) {
                  final hasSong = album.songIds.contains(widget.song.audioId);
                  return InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _toggleAlbum(album, hasSong),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              album.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodySmall.copyWith(
                                fontSize: 12,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          Container(
                            width: 16,
                            height: 16,
                            decoration: BoxDecoration(
                              color: hasSong
                                  ? AppColors.primary
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: hasSong
                                    ? AppColors.primary
                                    : Colors.white.withValues(alpha: 0.2),
                              ),
                            ),
                            child: hasSong
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 12,
                                    color: Colors.black,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
            loading: () => const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.primary,
                ),
              ),
            ),
            error: (_, __) => Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                isEn ? 'Could not load playlists' : 'خطا در بارگذاری لیست',
                style: AppTextStyles.bodySmall,
              ),
            ),
          ),
          const SizedBox(height: 4),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _openCreateAlbum,
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  isEn ? '+ Create New Album' : '+ ساخت آلبوم جدید',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final albumsAsync = ref.watch(albumsListProvider);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(song, isEn),
              Divider(
                height: 1,
                color: Colors.white.withValues(alpha: 0.10),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _menuItem(
                        icon: _isFavorite
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        iconColor: _isFavorite
                            ? AppColors.primary
                            : AppColors.textSecondary,
                        label: isEn
                            ? (_isFavorite
                                  ? 'Remove from Favorites'
                                  : 'Add to Favorites')
                            : (_isFavorite
                                  ? 'حذف از آهنگ‌های مورد علاقه'
                                  : 'افزودن به آهنگ‌های مورد علاقه'),
                        onTap: _toggleFavorite,
                      ),
                      _menuItem(
                        icon: Icons.playlist_add_rounded,
                        label: isEn
                            ? 'Add to album or playlist...'
                            : 'افزودن به آلبوم یا پلی‌لیست...',
                        onTap: () {
                          setState(
                            () => _playlistPickerOpen = !_playlistPickerOpen,
                          );
                        },
                      ),
                      if (_playlistPickerOpen)
                        _buildPlaylistPicker(albumsAsync, isEn),
                      _menuItem(
                        icon: Icons.lyrics_outlined,
                        label: isEn ? 'View Lyrics' : 'مشاهده متن ترانه',
                        onTap: () => _openLyrics(isEn),
                      ),
                      _menuItem(
                        icon: Icons.equalizer_rounded,
                        label: isEn ? 'Equalizer Settings' : 'تنظیمات اکولایزر',
                        onTap: _openEqualizer,
                      ),
                      _menuItem(
                        icon: Icons.share_rounded,
                        label: isEn ? 'Share Song' : 'اشتراک‌گذاری آهنگ',
                        onTap: () => _shareSong(isEn),
                      ),
                      _menuItem(
                        icon: _isDeleting
                            ? Icons.hourglass_top_rounded
                            : Icons.delete_outline_rounded,
                        iconColor: AppColors.error,
                        label: _isDeleting
                            ? (isEn ? 'Deleting…' : 'در حال حذف…')
                            : (isEn
                                  ? 'Delete from Device'
                                  : 'حذف از حافظه دستگاه'),
                        onTap: () => _deleteSong(isEn),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SongLyricsSheet extends ConsumerWidget {
  final SongModel song;
  final bool isEn;

  const _SongLyricsSheet({required this.song, required this.isEn});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyricsAsync = ref.watch(songLyricsProvider(song));
    return lyricsAsync.when(
      loading: () => const SizedBox(
        height: 220,
        child: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      ),
      error: (_, __) => LyricsSheetContent(
        song: song,
        lyrics: _fallbackLyrics(isEn),
        isEn: isEn,
      ),
      data: (lyrics) {
        if (lyrics == null || lyrics.isEmpty) {
          return LyricsSheetContent(
            song: song,
            lyrics: _fallbackLyrics(isEn),
            isEn: isEn,
          );
        }
        return LyricsSheetContent(song: song, lyrics: lyrics, isEn: isEn);
      },
    );
  }
}

SongLyrics _fallbackLyrics(bool isEn) {
  final lines = isEn
      ? const [
          LyricLine(text: 'No lyrics available for this track.'),
          LyricLine(text: 'You can still enjoy offline music playback.'),
        ]
      : const [
          LyricLine(text: 'متن اختصاصی برای این ترانه یافت نشد.'),
          LyricLine(
            text:
                'شما می‌توانید از شنیدن موسیقی آفلاین با کیفیت بالا لذت ببرید.',
          ),
        ];
  return SongLyrics(
    lines: lines,
    rawText: lines.map((line) => line.text).join('\n'),
  );
}
