import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/screens/albums/create_album_screen.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class AddToPlaylistSheet extends ConsumerWidget {
  final SongModel song;

  const AddToPlaylistSheet({super.key, required this.song});

  static Future<void> show(BuildContext context, SongModel song) {
    return showGlassModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AddToPlaylistSheet(song: song),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albumsAsync = ref.watch(albumsListProvider);
    final isEn = ref.watch(settingsProvider).localeCode == 'en';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textMuted.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isEn ? 'Add to Playlist' : 'افزودن به پلی‌لیست',
                  style: AppTextStyles.titleLarge,
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const CreateAlbumScreen(),
                      ),
                    );
                  },
                  icon: const Icon(
                    Icons.add_rounded,
                    color: AppColors.primary,
                    size: 18,
                  ),
                  label: Text(
                    isEn ? 'New Playlist' : 'پلی‌لیست جدید',
                    style: const TextStyle(color: AppColors.primary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.bodyMedium,
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: albumsAsync.when(
                data: (albums) {
                  if (albums.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: Text(
                          isEn
                              ? 'No playlists yet. Create one above.'
                              : 'هنوز پلی‌لیستی ندارید. از بالا یک مورد بسازید.',
                          style: AppTextStyles.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: albums.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final album = albums[index];
                      final alreadyIn = album.songIds.contains(song.audioId);
                      final gradient =
                          AppColors.albumGradients[album.colorIndex %
                              AppColors.albumGradients.length];

                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        leading: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: gradient),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.album_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        title: Text(
                          album.name,
                          style: AppTextStyles.titleMedium,
                        ),
                        subtitle: Text(
                          isEn
                              ? '${album.songIds.length} songs'
                              : '${album.songIds.length} آهنگ',
                          style: AppTextStyles.caption,
                        ),
                        trailing: Icon(
                          alreadyIn
                              ? Icons.check_circle_rounded
                              : Icons.add_circle_outline_rounded,
                          color: alreadyIn
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                        onTap: () async {
                          if (!alreadyIn) {
                            await ref
                                .read(musicRepositoryProvider)
                                .addSongToAlbum(album.id, song.audioId);
                            ref.invalidate(albumsListProvider);
                          }
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                alreadyIn
                                    ? (isEn
                                          ? 'Already in ${album.name}'
                                          : 'این آهنگ از قبل در ${album.name} وجود دارد')
                                    : (isEn
                                          ? 'Added to ${album.name}'
                                          : 'به ${album.name} اضافه شد'),
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                      );
                    },
                  );
                },
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),
                ),
                error: (_, __) => Center(
                  child: Text(
                    isEn ? 'Could not load playlists' : 'خطا در بارگذاری لیست',
                    style: AppTextStyles.bodyMedium,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
