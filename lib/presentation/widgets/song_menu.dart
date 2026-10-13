import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../data/datasources/local/isar_service.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/song_model.dart';
import '../providers/music_providers.dart';

/// =============================================
/// 🎵 منوی سه‌نقطه‌ای آهنگ
/// در همه لیست‌های آهنگ استفاده میشه
/// =============================================
void showSongMenu(
  BuildContext context,
  WidgetRef ref,
  SongModel song, {
  int? albumId,
  VoidCallback? onChanged,
}) {
  showModalBottomSheet(
    context: context,
    backgroundColor: AppColors.tertiary,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (context) => _SongMenuContent(
      song: song,
      albumId: albumId,
      onChanged: onChanged,
    ),
  );
}

class _SongMenuContent extends ConsumerWidget {
  final SongModel song;
  final int? albumId;
  final VoidCallback? onChanged;

  const _SongMenuContent({
    required this.song,
    this.albumId,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // هدر
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.textDisabled,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                song.title,
                style: AppTextStyles.headline6,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                song.artist,
                style: AppTextStyles.songArtist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        Divider(color: AppColors.surface, height: 1),

        // افزودن به آلبوم
        _MenuItem(
          icon: Icons.album_rounded,
          label: 'افزودن به آلبوم',
          onTap: () => _addToAlbum(context, ref),
        ),

        // حذف از این آلبوم - فقط موقع صدا زدن از آلبوم
        if (albumId != null)
          _MenuItem(
            icon: Icons.album_outlined,
            label: 'حذف از این آلبوم',
            onTap: () => _removeFromAlbum(context, ref),
          ),

        // علاقه‌مندی
        _MenuItem(
          icon: song.isFavorite
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          label: song.isFavorite
              ? 'حذف از علاقه‌مندی‌ها'
              : 'افزودن به علاقه‌مندی‌ها',
          iconColor: song.isFavorite ? AppColors.error : null,
          onTap: () => _toggleFavorite(context, ref),
        ),

        // اطلاعات آهنگ
        _MenuItem(
          icon: Icons.info_outline_rounded,
          label: 'اطلاعات آهنگ',
          onTap: () => _showSongInfo(context),
        ),

        // حذف از کتابخانه
        _MenuItem(
          icon: Icons.delete_outline_rounded,
          label: 'حذف از کتابخانه',
          iconColor: AppColors.error,
          labelColor: AppColors.error,
          onTap: () => _deleteFromLibrary(context, ref),
        ),

        const SizedBox(height: 16),
      ],
    );
  }

  // =============================================
  // ➕ افزودن به آلبوم
  // =============================================
  Future<void> _addToAlbum(BuildContext context, WidgetRef ref) async {
    final isarService = ref.read(isarServiceProvider);
    final albums = await isarService.getAllAlbums();

    if (!context.mounted) return;

    if (albums.isEmpty) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ابتدا یک آلبوم ایجاد کنید!'),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.tertiary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('انتخاب آلبوم', style: AppTextStyles.headline6),
            ),
            Divider(color: AppColors.surface, height: 1),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: albums.length,
                itemBuilder: (context, index) {
                  return _AlbumPickerTile(
                    album: albums[index],
                    onTap: () => _performAddToAlbum(
                      context,
                      ref,
                      albums[index],
                      isarService,
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }

  Future<void> _performAddToAlbum(
    BuildContext context,
    WidgetRef ref,
    AlbumModel album,
    IsarService isarService,
  ) async {
    await isarService.addSongToAlbum(album.id, song.id);

    if (!context.mounted) return;

    // بستن sheet آلبوم و منو
    Navigator.pop(context);
    Navigator.pop(context);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('آهنگ به «${album.name}» اضافه شد!'),
        backgroundColor: AppColors.primary,
      ),
    );

    onChanged?.call();
  }

  // =============================================
  // 🗑️ حذف از آلبوم
  // =============================================
  Future<void> _removeFromAlbum(BuildContext context, WidgetRef ref) async {
    final confirmed = await _confirmDialog(
      context,
      title: 'حذف از آلبوم',
      message: 'آیا می‌خواهید این آهنگ از آلبوم حذف شود؟',
    );

    if (!confirmed || !context.mounted || albumId == null) return;

    await ref.read(isarServiceProvider).removeSongFromAlbum(albumId!, song.id);

    if (!context.mounted) return;
    Navigator.pop(context);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('آهنگ از آلبوم حذف شد!'),
        backgroundColor: AppColors.primary,
      ),
    );

    onChanged?.call();
  }

  // =============================================
  // ❤️ تغییر وضعیت علاقه‌مندی
  // =============================================
  Future<void> _toggleFavorite(BuildContext context, WidgetRef ref) async {
    try {
      song.isFavorite = !song.isFavorite;
      await ref.read(isarServiceProvider).saveSong(song);
      ref.invalidate(favoriteSongsProvider);
    } catch (e) {
      debugPrint('Error toggling favorite: $e');
    }

    if (!context.mounted) return;
    Navigator.pop(context);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          song.isFavorite
              ? 'به علاقه‌مندی‌ها اضافه شد!'
              : 'از علاقه‌مندی‌ها حذف شد!',
        ),
        backgroundColor: AppColors.primary,
      ),
    );

    onChanged?.call();
  }


  // =============================================
  // ℹ️ اطلاعات آهنگ
  // =============================================
  Future<void> _showSongInfo(BuildContext context) async {
    if (!context.mounted) return;
    Navigator.pop(context);

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.tertiary,
        title: Text('اطلاعات آهنگ', style: AppTextStyles.headline6),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _infoRow('عنوان', song.title),
            _infoRow('خواننده', song.artist),
            _infoRow('آلبوم', song.album),
            _infoRow('سبک', song.genre ?? 'نامشخص'),
            _infoRow('شماره قطعه', song.trackNumber?.toString() ?? 'نامشخص'),
            _infoRow('مدت زمان', _formatDuration(song.duration)),
            _infoRow('تعداد پخش', song.playCount.toString()),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(
              'بستن',
              style: AppTextStyles.button.copyWith(color: AppColors.primary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label: ', style: AppTextStyles.body2Secondary),
          Expanded(child: Text(value, style: AppTextStyles.body2)),
        ],
      ),
    );
  }

  // =============================================
  // 🗑️ حذف از کتابخانه
  // =============================================
  Future<void> _deleteFromLibrary(BuildContext context, WidgetRef ref) async {
    final confirmed = await _confirmDialog(
      context,
      title: 'حذف از کتابخانه',
      message:
          'آیا می‌خواهید این آهنگ برای همیشه از کتابخانه حذف شود؟ این عمل '
          'قابل بازگشت نیست!',
    );

    if (!confirmed || !context.mounted) return;

    try {
      await ref.read(isarServiceProvider).deleteSong(song.id);
      ref.invalidate(allSongsProvider);
      ref.invalidate(favoriteSongsProvider);
    } catch (e) {
      debugPrint('Error deleting song: $e');
    }

    if (!context.mounted) return;
    Navigator.pop(context);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('آهنگ از کتابخانه حذف شد!'),
        backgroundColor: AppColors.error,
      ),
    );

    onChanged?.call();
  }

  // =============================================
  // ❓ دیالوگ تایید
  // =============================================
  Future<bool> _confirmDialog(
    BuildContext context, {
    required String title,
    required String message,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.tertiary,
        title: Text(title, style: AppTextStyles.headline6),
        content: Text(message, style: AppTextStyles.body2),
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
    return result ?? false;
  }

  String _formatDuration(int milliseconds) {
    final duration = Duration(milliseconds: milliseconds);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}

/// =============================================
/// آیتم منو
/// =============================================
class _MenuItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? iconColor;
  final Color? labelColor;
  final VoidCallback onTap;

  const _MenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconColor,
    this.labelColor,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Icon(
        icon,
        size: 22,
        color: iconColor ?? AppColors.textSecondary,
      ),
      title: Text(
        label,
        style: AppTextStyles.body2.copyWith(color: labelColor),
      ),
    );
  }
}

/// =============================================
/// آیتم انتخاب آلبوم
/// =============================================
class _AlbumPickerTile extends StatelessWidget {
  final AlbumModel album;
  final VoidCallback onTap;

  const _AlbumPickerTile({required this.album, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: const Icon(
        Icons.album_rounded,
        size: 22,
        color: AppColors.primary,
      ),
      title: Text(
        album.name,
        style: AppTextStyles.body2,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        album.artist,
        style: AppTextStyles.caption,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

