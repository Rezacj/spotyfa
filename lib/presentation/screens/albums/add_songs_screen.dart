import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/data/models/album_model.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';

class AddSongsScreen extends ConsumerStatefulWidget {
  final AlbumModel album;

  const AddSongsScreen({super.key, required this.album});

  @override
  ConsumerState<AddSongsScreen> createState() => _AddSongsScreenState();
}

class _AddSongsScreenState extends ConsumerState<AddSongsScreen> {
  late Set<int> _selectedSongIds;

  @override
  void initState() {
    super.initState();
    _selectedSongIds = Set<int>.from(widget.album.songIds);
  }

  Future<void> _saveSelection() async {
    widget.album.songIds = _selectedSongIds.toList();
    await ref.read(musicRepositoryProvider).updateAlbum(widget.album);
    ref.invalidate(albumsListProvider);

    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final songsAsync = ref.watch(songsListProvider);
    final isEn = ref.watch(settingsProvider).localeCode == 'en';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          isEn
              ? 'Add to ${widget.album.name}'
              : 'افزودن به ${widget.album.name}',
          style: AppTextStyles.titleMedium,
        ),
        actions: [
          TextButton(
            onPressed: _saveSelection,
            child: Text(
              isEn ? 'Save' : 'ثبت',
              style: const TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      body: songsAsync.when(
        data: (songs) {
          if (songs.isEmpty) {
            return Center(
              child: Text(
                isEn
                    ? 'No songs found in library.'
                    : 'هیچ آهنگی در کتابخانه وجود ندارد.',
                style: AppTextStyles.bodyMedium,
              ),
            );
          }
          return ListView.builder(
            itemCount: songs.length,
            itemBuilder: (context, index) {
              final song = songs[index];
              final isSelected = _selectedSongIds.contains(song.audioId);

              return CheckboxListTile(
                activeColor: AppColors.primary,
                checkColor: Colors.black,
                value: isSelected,
                secondary: ArtworkCache.buildArtwork(
                  song.audioId,
                  uri: song.uri,
                  title: song.title,
                  artist: song.artist,
                  quality: ArtworkQuality.thumbnail,
                  size: 44,
                  borderRadius: 8,
                ),
                title: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyLarge,
                ),
                subtitle: Text(
                  '${song.artist} • ${song.album}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption,
                ),
                onChanged: (val) {
                  setState(() {
                    if (val == true) {
                      _selectedSongIds.add(song.audioId);
                    } else {
                      _selectedSongIds.remove(song.audioId);
                    }
                  });
                },
              );
            },
          );
        },
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
        error: (_, __) => Center(
          child: Text(
            isEn
                ? 'Could not load songs.'
                : 'امکان بارگذاری آهنگ‌ها وجود ندارد.',
            style: AppTextStyles.bodyMedium,
          ),
        ),
      ),
    );
  }
}
