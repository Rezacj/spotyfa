import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../data/datasources/local/isar_service.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/song_model.dart';
import 'add_songs_screen.dart';

class CreateAlbumScreen extends ConsumerStatefulWidget {
  final AlbumModel? existingAlbum;

  const CreateAlbumScreen({super.key, this.existingAlbum});

  @override
  ConsumerState<CreateAlbumScreen> createState() => _CreateAlbumScreenState();
}

class _CreateAlbumScreenState extends ConsumerState<CreateAlbumScreen> {
  final TextEditingController _nameController = TextEditingController();
  List<SongModel> _albumSongs = [];
  String? _nameError;
  String? _coverPath;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.existingAlbum != null) {
      _nameController.text = widget.existingAlbum!.name;
      _coverPath = widget.existingAlbum!.coverPath;
      _loadAlbumSongs();
    }
  }

  Future<void> _loadAlbumSongs() async {
    final isarService = ref.read(isarServiceProvider);
    final songs = await isarService.getAlbumSongs(widget.existingAlbum!.id);
    setState(() {
      _albumSongs = songs;
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  bool get _canSave =>
      _nameController.text.trim().isNotEmpty && _albumSongs.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.secondary,
      appBar: AppBar(
        backgroundColor: AppColors.secondary,
        leading: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: const Icon(
            Icons.arrow_back_ios_new_rounded, // RTL آگاه
            size: 20,
            color: AppColors.textPrimary,
          ),
        ),
        title: Text(
          widget.existingAlbum != null ? 'ویرایش آلبوم' : 'آلبوم جدید',
          style: AppTextStyles.headline4,
        ),
        actions: [
          // دکمه ذخیره - فقط متن سبز
          TextButton(
            onPressed: _canSave && !_isLoading ? _saveAlbum : null,
            child: _isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      color: AppColors.primary,
                      strokeWidth: 2,
                    ),
                  )
                : Text(
                    'ذخیره',
                    style: AppTextStyles.button.copyWith(
                      color:
                          _canSave ? AppColors.primary : AppColors.textTertiary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 80),
          // =============================================
          // عکس کاور
          // =============================================
          Center(
            child: GestureDetector(
              onTap: _showCoverPicker,
              child: Stack(
                children: [
                  // عکس کاور
                  Container(
                    width: 160,
                    height: 160,
                    decoration: BoxDecoration(
                      color: AppColors.tertiary,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.3),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: _coverPath != null
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(
                              File(_coverPath!),
                              width: 160,
                              height: 160,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stack) =>
                                  _placeholderCover(),
                            ),
                          )
                        : _placeholderCover(),
                  ),
                  // دکمه ویرایش - مداد با بک‌گراند سبز
                  Positioned(
                    bottom: 8,
                    left: 8,
                    child: GestureDetector(
                      onTap: _showCoverPicker,
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withOpacity(0.4),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.edit_rounded,
                          size: 18,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),
          // =============================================
          // فیلد نام آلبوم
          // =============================================
          TextField(
            controller: _nameController,
            style: AppTextStyles.body1,
            maxLength: 50,
            onChanged: (value) {
              setState(() {
                _nameError = null;
              });
            },
            decoration: InputDecoration(
              hintText: 'نام آلبوم را وارد کنید...',
              hintStyle: AppTextStyles.body2Secondary,
              counterText: '',
              errorText: _nameError,
              errorStyle: const TextStyle(
                color: AppColors.error,
                fontSize: 12,
              ),
              filled: true,
              fillColor: AppColors.surface, // رنگ متفاوت از پس‌زمینه
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(
                  color: AppColors.primary,
                  width: 1,
                ),
              ),
            ),
          ),
          const SizedBox(height: 24),
          // =============================================
          // لیست آهنگ‌ها
          // =============================================
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'لیست آهنگ‌ها',
                style: AppTextStyles.headline5,
              ),
              Text(
                '${_albumSongs.length} آهنگ',
                style: AppTextStyles.caption,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_albumSongs.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: Text('هنوز آهنگی اضافه نشده!'),
              ),
            )
          else
            Column(
              children: _albumSongs.map((song) {
                return _buildSongTile(song);
              }).toList(),
            ),
          const SizedBox(height: 8),
          // دکمه افزودن آهنگ
          GestureDetector(
            onTap: _addSongs,
            child: Container(
              height: 56,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.primary.withOpacity(0.5),
                  width: 1.5,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.add_rounded,
                    size: 20,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'افزودن آهنگ جدید',
                    style: AppTextStyles.button.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _placeholderCover() {
    return Container(
      width: 160,
      height: 160,
      decoration: BoxDecoration(
        color: AppColors.tertiary,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(
        Icons.album_rounded,
        size: 64,
        color: AppColors.textSecondary,
      ),
    );
  }

  void _showCoverPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.tertiary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Text(
                'انتخاب عکس کاور',
                style: AppTextStyles.headline5,
              ),
              const SizedBox(height: 16),
              // گالری
              ListTile(
                leading: const Icon(
                  Icons.photo_library_rounded,
                  color: AppColors.primary,
                ),
                title: Text(
                  'گالری',
                  style: AppTextStyles.body1,
                ),
                onTap: () {
                  Navigator.pop(context);
                  _pickFromGallery();
                },
              ),
              // عکس‌های پیش‌فرض
              _buildDefaultCoverItem('assets/covers/cover1.png', 'کاور ۱'),
              _buildDefaultCoverItem('assets/covers/cover2.png', 'کاور ۲'),
              _buildDefaultCoverItem('assets/covers/cover3.png', 'کاور ۳'),
              _buildDefaultCoverItem('assets/covers/cover4.png', 'کاور ۴'),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDefaultCoverItem(String assetPath, String label) {
    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.asset(
          assetPath,
          width: 40,
          height: 40,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stack) => Container(
            width: 40,
            height: 40,
            color: AppColors.surface,
            child: const Icon(Icons.album_rounded, size: 20),
          ),
        ),
      ),
      title: Text(
        label,
        style: AppTextStyles.body1,
      ),
      onTap: () {
        setState(() {
          _coverPath = assetPath;
        });
        Navigator.pop(context);
      },
    );
  }

  Future<void> _pickFromGallery() async {
    // TODO: با image_picker از گالری انتخاب کن
    // فعلاً placeholder
  }

  Widget _buildSongTile(SongModel song) {
    return Container(
      height: 56,
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: AppColors.tertiary,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.drag_indicator_rounded,
            size: 20,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  style: AppTextStyles.songTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  _formatDuration(song.duration),
                  style: AppTextStyles.songArtist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () {
              setState(() {
                _albumSongs.remove(song);
              });
            },
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.error.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.delete_rounded,
                size: 20,
                color: AppColors.error,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addSongs() async {
    final result = await Navigator.of(context).push<List<SongModel>>(
      MaterialPageRoute(
        builder: (context) => AddSongsScreen(
          album: widget.existingAlbum ?? AlbumModel()
            ..name = _nameController.text,
          existingSongs: _albumSongs,
        ),
      ),
    );

    if (result != null && result.isNotEmpty) {
      setState(() {
        _albumSongs = result;
      });
    }
  }

  Future<void> _saveAlbum() async {
    final name = _nameController.text.trim();

    if (name.isEmpty) {
      setState(() {
        _nameError = 'لطفاً نام آلبوم را وارد کنید!';
      });
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final isarService = ref.read(isarServiceProvider);

      final album = widget.existingAlbum ?? AlbumModel();
      album.name = name;
      album.artist = 'نامشخص';
      album.coverPath = _coverPath;

      await isarService.saveAlbum(album);

      for (final song in _albumSongs) {
        await isarService.addSongToAlbum(album.id, song.id);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('آلبوم "$name" ذخیره شد!'),
            backgroundColor: AppColors.primary,
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      debugPrint('Error saving album: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('خطا در ذخیره آلبوم: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  String _formatDuration(int milliseconds) {
    final duration = Duration(milliseconds: milliseconds);
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }
}
