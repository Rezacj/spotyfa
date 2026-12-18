import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/screens/albums/album_detail_screen.dart';
import 'package:spotyfa/presentation/screens/albums/create_album_screen.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class AlbumsScreen extends ConsumerWidget {
  const AlbumsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albumsAsync = ref.watch(albumsListProvider);
    final favSongsCount =
        ref.watch(favoriteSongsProvider).valueOrNull?.length ?? 0;
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );

    final responsive = ResponsiveLayout.of(context);
    final horizontalPad = responsive.horizontalPadding;
    final columns = responsive.albumGridColumns;

    final scrollView = CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(horizontalPad, 16, horizontalPad, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    isEn ? 'Albums & Playlists' : 'آلبوم‌ها و پلی‌لیست‌ها',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.titleLarge,
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.add_circle_outline_rounded,
                    color: AppColors.primary,
                    size: 28,
                  ),
                  tooltip: isEn ? 'Create Album' : 'ساخت آلبوم جدید',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const CreateAlbumScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),

        // Virtual Favorites Album Card
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPad,
              vertical: 6,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: responsive.isDesktop ? 560 : double.infinity,
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => AlbumDetailScreen(
                        isFavoriteCollection: true,
                        title: isEn ? 'Favorite Songs' : 'آهنگ‌های مورد علاقه',
                        gradient: AppColors.albumGradients[1],
                      ),
                    ),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: AppColors.albumGradients[1],
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.favorite_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEn ? 'Favorite Songs' : 'آهنگ‌های مورد علاقه',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isEn
                                  ? '$favSongsCount songs'
                                  : '$favSongsCount آهنگ برگزیده',
                              style: AppTextStyles.caption.copyWith(
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.arrow_forward_ios_rounded,
                        color: Colors.white70,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),

        // Responsive Multi-Column User Albums Grid
        albumsAsync.when(
          data: (albums) {
            if (albums.isEmpty) {
              return SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      isEn
                          ? 'No albums yet. Tap + above to create one.'
                          : 'هنوز هیچ آلبومی نساخته‌اید. با دکمه + بالا شروع کنید.',
                      style: AppTextStyles.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              );
            }

            return SliverPadding(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPad,
                vertical: 12,
              ),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: responsive.isSmallPhone ? 0.80 : 0.84,
                ),
                delegate: SliverChildBuilderDelegate((context, index) {
                  final album = albums[index];
                  final gradient =
                      AppColors.albumGradients[album.colorIndex %
                          AppColors.albumGradients.length];

                  return RepaintBoundary(
                    child: GestureDetector(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => AlbumDetailScreen(
                              albumId: album.id,
                              title: album.name,
                              gradient: gradient,
                            ),
                          ),
                        );
                      },
                      child: GlassContainer(
                        solidColor: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Container(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: gradient,
                                    begin: AlignmentDirectional.topStart,
                                    end: AlignmentDirectional.bottomEnd,
                                  ),
                                  borderRadius: const BorderRadius.vertical(
                                    top: Radius.circular(16),
                                  ),
                                ),
                                child: const Center(
                                  child: Icon(
                                    Icons.album_rounded,
                                    color: Colors.white70,
                                    size: 48,
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    album.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.titleMedium,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    isEn
                                        ? '${album.songIds.length} tracks'
                                        : '${album.songIds.length} آهنگ',
                                    style: AppTextStyles.caption.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }, childCount: albums.length),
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
                    ? 'Could not load albums.'
                    : 'امکان بارگذاری آلبوم‌ها وجود ندارد.',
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
