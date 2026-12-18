import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/data/models/album_model.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class CreateAlbumScreen extends ConsumerStatefulWidget {
  const CreateAlbumScreen({super.key});

  @override
  ConsumerState<CreateAlbumScreen> createState() => _CreateAlbumScreenState();
}

class _CreateAlbumScreenState extends ConsumerState<CreateAlbumScreen> {
  final TextEditingController _nameController = TextEditingController();
  int _selectedColorIndex = 0;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _saveAlbum() async {
    final isEn = ref.read(settingsProvider).localeCode == 'en';
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Please enter an album name.'
                : 'لطفاً نام آلبوم را وارد کنید.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    final album = AlbumModel.create(
      name: name,
      colorIndex: _selectedColorIndex,
    );

    await ref.read(musicRepositoryProvider).createAlbum(album);
    ref.invalidate(albumsListProvider);

    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final isEn = ref.watch(settingsProvider).localeCode == 'en';

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          isEn ? 'Create Album' : 'ایجاد آلبوم جدید',
          style: AppTextStyles.titleMedium,
        ),
        actions: [
          TextButton(
            onPressed: _saveAlbum,
            child: Text(
              isEn ? 'Save' : 'ذخیره',
              style: const TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: AppColors.albumGradients[_selectedColorIndex],
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black45,
                          blurRadius: 16,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.album_rounded,
                      size: 54,
                      color: Colors.white70,
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  isEn ? 'Album Name' : 'نام آلبوم',
                  style: AppTextStyles.titleMedium,
                ),
                const SizedBox(height: 8),
                GlassContainer(
                  solidColor: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                  child: TextField(
                    controller: _nameController,
                    autofocus: true,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: isEn
                          ? 'e.g., Road Trip, Chill...'
                          : 'مثلاً: موزیک‌های جاده، آرامش...',
                      hintStyle: const TextStyle(color: AppColors.textMuted),
                      filled: true,
                      fillColor: Colors.transparent,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(
                          color: AppColors.primary,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  isEn ? 'Color Theme' : 'انتخاب رنگ',
                  style: AppTextStyles.titleMedium,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 50,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: AppColors.albumGradients.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, index) {
                      final isSelected = _selectedColorIndex == index;
                      return GestureDetector(
                        onTap: () =>
                            setState(() => _selectedColorIndex = index),
                        child: Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: AppColors.albumGradients[index],
                              begin: AlignmentDirectional.topStart,
                              end: AlignmentDirectional.bottomEnd,
                            ),
                            shape: BoxShape.circle,
                            border: isSelected
                                ? Border.all(color: Colors.white, width: 3)
                                : null,
                          ),
                          child: isSelected
                              ? const Icon(
                                  Icons.check,
                                  color: Colors.white,
                                  size: 20,
                                )
                              : null,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
