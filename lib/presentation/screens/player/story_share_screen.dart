import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/data/datasources/local/isar_service.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class StoryBackgroundPreset {
  final String id;
  final String nameFa;
  final String nameEn;
  final List<Color> colors;
  final Color accentColor;
  final bool isAnimated;
  final bool isMinimalLines;

  const StoryBackgroundPreset({
    required this.id,
    required this.nameFa,
    required this.nameEn,
    required this.colors,
    required this.accentColor,
    this.isAnimated = false,
    this.isMinimalLines = false,
  });
}

const List<StoryBackgroundPreset> _storyPresets = [
  StoryBackgroundPreset(
    id: 'aurora',
    nameFa: 'شفق قطبی',
    nameEn: 'Aurora',
    colors: [Color(0xFF062825), Color(0xFF0D4E47), Color(0xFF1A1446)],
    accentColor: Color(0xFF2DD4BF),
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'neon',
    nameFa: 'نئون ویو',
    nameEn: 'Neon Wave',
    colors: [Color(0xFF23083A), Color(0xFF701A75), Color(0xFF0B2545)],
    accentColor: Color(0xFFE879F9),
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'sunset',
    nameFa: 'غروب',
    nameEn: 'Liquid Sunset',
    colors: [Color(0xFF451020), Color(0xFFB43E29), Color(0xFF2B122A)],
    accentColor: Color(0xFFFB923C),
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'emerald',
    nameFa: 'زمرد شب',
    nameEn: 'Emerald',
    colors: [Color(0xFF09120D), Color(0xFF0D2E1D), Color(0xFF060807)],
    accentColor: AppColors.primary,
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'prism',
    nameFa: 'هولوگرام',
    nameEn: 'Prism Holo',
    colors: [Color(0xFF1E2952), Color(0xFF4C1D95), Color(0xFF0F766E)],
    accentColor: Color(0xFF67E8F9),
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'velvet',
    nameFa: 'مخمل سرخ',
    nameEn: 'Velvet Rose',
    colors: [Color(0xFF340B1A), Color(0xFF6D1732), Color(0xFF160912)],
    accentColor: Color(0xFFFB7185),
    isAnimated: false,
  ),
  StoryBackgroundPreset(
    id: 'pastel',
    nameFa: 'پاستل ابری',
    nameEn: 'Pastel Dream',
    colors: [Color(0xFF2E294E), Color(0xFF4A4E69), Color(0xFF3A5A6B)],
    accentColor: Color(0xFFC4B5FD),
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'ocean',
    nameFa: 'اقیانوس',
    nameEn: 'Deep Ocean',
    colors: [Color(0xFF041527), Color(0xFF0B3B5E), Color(0xFF040C17)],
    accentColor: Color(0xFF38BDF8),
    isAnimated: false,
  ),
  StoryBackgroundPreset(
    id: 'noir',
    nameFa: 'مینیمال',
    nameEn: 'Minimal Noir',
    colors: [Color(0xFF141414), Color(0xFF1F1F22), Color(0xFF0B0B0C)],
    accentColor: Color(0xFFE5E7EB),
    isAnimated: false,
    isMinimalLines: true,
  ),
  StoryBackgroundPreset(
    id: 'golden',
    nameFa: 'ساعت طلایی',
    nameEn: 'Golden Hour',
    colors: [Color(0xFF2B1B0E), Color(0xFF5C3414), Color(0xFF171009)],
    accentColor: Color(0xFFFBBF24),
    isAnimated: false,
  ),
];

class StoryShareScreen extends ConsumerStatefulWidget {
  final SongModel initialSong;

  const StoryShareScreen({super.key, required this.initialSong});

  @override
  ConsumerState<StoryShareScreen> createState() => _StoryShareScreenState();
}

class _StoryShareScreenState extends ConsumerState<StoryShareScreen>
    with SingleTickerProviderStateMixin {
  final GlobalKey _storyBoundaryKey = GlobalKey();
  late final AnimationController _bgAnimController;
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;

  late int _boundAudioId;
  int _selectedPresetIndex = 0;
  bool _isExporting = false;
  bool _isSavingMetadata = false;

  static const String _logoSvg = '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M5 9.5C9.5 8 14.5 8.3 18.5 10.5" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/>
  <path d="M6.5 13C10.2 11.8 14.2 12 17.3 13.8" stroke="currentColor" stroke-width="1.9" stroke-linecap="round"/>
  <path d="M8 16.2C10.8 15.3 13.8 15.5 16 16.8" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"/>
</svg>
''';

  @override
  void initState() {
    super.initState();
    _boundAudioId = widget.initialSong.audioId;
    _titleController = TextEditingController(text: widget.initialSong.title);
    _artistController = TextEditingController(text: widget.initialSong.artist);

    _bgAnimController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
  }

  @override
  void dispose() {
    _bgAnimController.dispose();
    _titleController.dispose();
    _artistController.dispose();
    super.dispose();
  }

  void _syncWithActiveSong(SongModel? activeSong) {
    if (activeSong == null) return;
    if (activeSong.audioId != _boundAudioId) {
      _boundAudioId = activeSong.audioId;
      _titleController.text = activeSong.title;
      _artistController.text = activeSong.artist;
    }
  }

  void _selectPreset(int index) {
    setState(() => _selectedPresetIndex = index);
    final preset = _storyPresets[index];
    if (preset.isAnimated) {
      if (!_bgAnimController.isAnimating) {
        _bgAnimController.repeat();
      }
    } else {
      if (_bgAnimController.isAnimating) {
        _bgAnimController.stop();
      }
    }
  }

  Future<void> _saveMetadataToLibrary(SongModel song, bool isEn) async {
    final newTitle = _titleController.text.trim();
    final newArtist = _artistController.text.trim();
    if (newTitle.isEmpty || newArtist.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Title and artist cannot be empty.'
                : 'نام آهنگ و نام هنرمند نمی‌تواند خالی باشد.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isSavingMetadata = true);
    try {
      final isarService = ref.read(isarServiceProvider);
      final record = await isarService.getSongByAudioId(song.audioId);
      if (record != null) {
        record.title = newTitle;
        record.artist = newArtist;
        await isarService.updateSong(record);
      } else {
        song.title = newTitle;
        song.artist = newArtist;
        await isarService.updateSong(song);
      }
      ref
          .read(playerNotifierProvider.notifier)
          .updateSongMetadata(song.audioId, title: newTitle, artist: newArtist);
      ref.invalidate(songsListProvider);
      ref.invalidate(artistsListProvider);
      ref.invalidate(favoriteSongsProvider);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Song info saved to your library.'
                : 'مشخصات آهنگ در کتابخانه ذخیره شد.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not save changes to library.'
                : 'امکان ذخیره تغییرات در کتابخانه وجود ندارد.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSavingMetadata = false);
    }
  }

  Future<void> _exportAndShareStory(bool isEn) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);

    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _storyBoundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        throw StateError('Story preview is not ready.');
      }

      // Render 9:16 composition targeting crisp 1080px-wide PNG
      final renderWidth = boundary.size.width > 0 ? boundary.size.width : 340.0;
      final pixelRatio = (1080.0 / renderWidth).clamp(2.5, 4.0);
      final ui.Image image = await boundary.toImage(pixelRatio: pixelRatio);
      final ByteData? byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      image.dispose();
      if (byteData == null) {
        throw StateError('Failed to encode story PNG.');
      }

      final tempDir = await getTemporaryDirectory();
      await _pruneOldStoryTempFiles(tempDir);
      final outPath = p.join(
        tempDir.path,
        'spotyfa_story_${DateTime.now().millisecondsSinceEpoch}.png',
      );
      final outFile = File(outPath);
      await outFile.writeAsBytes(byteData.buffer.asUint8List(), flush: true);

      final rawTitle = _titleController.text.trim();
      final rawArtist = _artistController.text.trim();
      final shareTitle = rawTitle.isEmpty ? widget.initialSong.title : rawTitle;
      final shareArtist = rawArtist.isEmpty
          ? widget.initialSong.artist
          : rawArtist;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(outFile.path, mimeType: 'image/png')],
          text: '$shareTitle — $shareArtist',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not share story image. Please try again.'
                : 'امکان ساخت یا اشتراک‌گذاری تصویر استوری وجود ندارد.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _pruneOldStoryTempFiles(Directory tempDir) async {
    try {
      final files = tempDir
          .listSync()
          .whereType<File>()
          .where(
            (f) =>
                p.basename(f.path).startsWith('spotyfa_story_') &&
                p.basename(f.path).endsWith('.png'),
          )
          .toList();
      if (files.length <= 3) return;
      files.sort(
        (a, b) => a.statSync().modified.compareTo(b.statSync().modified),
      );
      for (var i = 0; i < files.length - 3; i++) {
        try {
          await files[i].delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SongModel?>(
      playerNotifierProvider.select((s) => s.currentSong),
      (_, next) => _syncWithActiveSong(next),
    );
    final activeSong = ref.watch(
      playerNotifierProvider.select((s) => s.currentSong),
    );

    final song = activeSong ?? widget.initialSong;
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final preset = _storyPresets[_selectedPresetIndex];
    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;

    Widget buildStoryPreview(double maxCanvasWidth) {
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxCanvasWidth),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              boxShadow: [
                BoxShadow(
                  color: preset.accentColor.withValues(alpha: 0.24),
                  blurRadius: 34,
                  spreadRadius: 2,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: RepaintBoundary(
                key: _storyBoundaryKey,
                child: AspectRatio(
                  aspectRatio: 9 / 16,
                  child: _StoryArtworkCanvas(
                    song: song,
                    preset: preset,
                    animation: _bgAnimController,
                    titleListenable: _titleController,
                    artistListenable: _artistController,
                    logoSvg: _logoSvg,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget buildControlsColumn() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 10 Selectable Background Presets
          GlassContainer(
            solidColor: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isEn ? 'Story Backgrounds' : 'پس‌زمینه استوری',
                      style: AppTextStyles.titleMedium,
                    ),
                    Text(
                      '${_selectedPresetIndex + 1} / ${_storyPresets.length}',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 88,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _storyPresets.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final item = _storyPresets[index];
                      final selected = index == _selectedPresetIndex;
                      return GestureDetector(
                        onTap: () => _selectPreset(index),
                        child: SizedBox(
                          width: 62,
                          child: Column(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                width: 54,
                                height: 64,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: item.colors,
                                  ),
                                  border: Border.all(
                                    color: selected
                                        ? AppColors.primary
                                        : Colors.white.withValues(alpha: 0.16),
                                    width: selected ? 2.4 : 1.0,
                                  ),
                                  boxShadow: selected
                                      ? [
                                          BoxShadow(
                                            color: item.accentColor.withValues(
                                              alpha: 0.45,
                                            ),
                                            blurRadius: 12,
                                          ),
                                        ]
                                      : const [],
                                ),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: item.accentColor.withValues(
                                          alpha: 0.32,
                                        ),
                                        border: Border.all(
                                          color: item.accentColor.withValues(
                                            alpha: 0.8,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (selected)
                                      const Icon(
                                        Icons.check_rounded,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                isEn ? item.nameEn : item.nameFa,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.caption.copyWith(
                                  color: selected
                                      ? AppColors.primary
                                      : AppColors.textSecondary,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Editable Song Title & Artist Card
          GlassContainer(
            solidColor: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      isEn ? 'Song Details' : 'ویرایش مشخصات استوری',
                      style: AppTextStyles.titleMedium,
                    ),
                    TextButton.icon(
                      onPressed: _isSavingMetadata
                          ? null
                          : () => _saveMetadataToLibrary(song, isEn),
                      icon: _isSavingMetadata
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            )
                          : const Icon(
                              Icons.bookmark_added_outlined,
                              size: 16,
                              color: AppColors.primary,
                            ),
                      label: Text(
                        isEn ? 'Save to Library' : 'ذخیره در کتابخانه',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _titleController,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: isEn ? 'Song Title' : 'نام آهنگ',
                    labelStyle: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                    filled: true,
                    fillColor: AppColors.surfaceElevated.withValues(
                      alpha: 0.72,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.primary),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _artistController,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: isEn ? 'Artist Name' : 'نام خواننده',
                    labelStyle: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                    filled: true,
                    fillColor: AppColors.surfaceElevated.withValues(
                      alpha: 0.72,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.primary),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isExporting ? null : () => _exportAndShareStory(isEn),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
              icon: const Icon(Icons.share_rounded, size: 20),
              label: Text(
                isEn
                    ? 'Export & Share Instagram Story'
                    : 'ساخت و اشتراک‌گذاری استوری',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          isEn ? 'Instagram Story' : 'ساخت استوری اینستاگرام',
          style: AppTextStyles.titleLarge,
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: TextButton.icon(
              onPressed: _isExporting ? null : () => _exportAndShareStory(isEn),
              style: TextButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.black,
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 10 : 14,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              icon: _isExporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.black,
                      ),
                    )
                  : const Icon(Icons.ios_share_rounded, size: 17),
              label: Text(
                isEn ? 'Share' : 'اشتراک‌گذاری',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: responsive.useSplitDetailLayout
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: Padding(
                    padding: EdgeInsets.all(responsive.horizontalPadding),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 5,
                          child: SingleChildScrollView(
                            child: buildStoryPreview(
                              ((MediaQuery.sizeOf(context).height - 120) *
                                      9 /
                                      16)
                                  .clamp(240.0, 350.0),
                            ),
                          ),
                        ),
                        const SizedBox(width: 28),
                        Expanded(
                          flex: 6,
                          child: SingleChildScrollView(
                            child: buildControlsColumn(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  responsive.horizontalPadding,
                  8,
                  responsive.horizontalPadding,
                  28,
                ),
                children: [
                  buildStoryPreview(compact ? 260 : 340),
                  const SizedBox(height: 18),
                  buildControlsColumn(),
                ],
              ),
      ),
    );
  }
}

class _StoryArtworkCanvas extends StatelessWidget {
  final SongModel song;
  final StoryBackgroundPreset preset;
  final Animation<double> animation;
  final TextEditingController titleListenable;
  final TextEditingController artistListenable;
  final String logoSvg;

  const _StoryArtworkCanvas({
    required this.song,
    required this.preset,
    required this.animation,
    required this.titleListenable,
    required this.artistListenable,
    required this.logoSvg,
  });

  Widget _buildBackdrop(double w, double h, double t) {
    final angle = t * 2 * math.pi;
    final orbOffset1 = Offset(
      w * (0.28 + 0.16 * math.cos(angle)),
      h * (0.26 + 0.10 * math.sin(angle)),
    );
    final orbOffset2 = Offset(
      w * (0.72 + 0.16 * math.sin(angle)),
      h * (0.70 + 0.10 * math.cos(angle)),
    );

    return CustomPaint(
      painter: _StoryBackdropPainter(
        colors: preset.colors,
        accentColor: preset.accentColor,
        orb1: orbOffset1,
        orb2: orbOffset2,
        isMinimalLines: preset.isMinimalLines,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final coverSize = (w * 0.68).clamp(132.0, 260.0);

        return Stack(
          fit: StackFit.expand,
          children: [
            if (preset.isAnimated)
              AnimatedBuilder(
                animation: animation,
                builder: (context, _) => _buildBackdrop(w, h, animation.value),
              )
            else
              _buildBackdrop(w, h, 0.2),

            // Subtle dark vignette for crisp editorial typography contrast
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.28),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.42),
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
            ),

            // Instagram Story safe-zone composition (top ~11%, bottom ~13% safe margin)
            Padding(
              padding: EdgeInsets.fromLTRB(
                w * 0.08,
                h * 0.11,
                w * 0.08,
                h * 0.13,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.34),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.16),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: preset.accentColor,
                            shape: BoxShape.circle,
                          ),
                          child: SvgPicture.string(
                            logoSvg,
                            colorFilter: const ColorFilter.mode(
                              Colors.black,
                              BlendMode.srcIn,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        const Text(
                          'SpotyFa',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Centerpiece high-res album artwork & editable title/artist
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: coverSize,
                        height: coverSize,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.2),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              blurRadius: 28,
                              offset: const Offset(0, 14),
                            ),
                            BoxShadow(
                              color: preset.accentColor.withValues(alpha: 0.28),
                              blurRadius: 34,
                              spreadRadius: -4,
                            ),
                          ],
                        ),
                        child: ArtworkCache.buildArtwork(
                          song.audioId,
                          uri: song.uri,
                          title: song.title,
                          artist: song.artist,
                          size: coverSize,
                          borderRadius: 21,
                          quality: ArtworkQuality.highRes,
                        ),
                      ),
                      const SizedBox(height: 20),

                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: titleListenable,
                        builder: (context, titleVal, _) {
                          return ValueListenableBuilder<TextEditingValue>(
                            valueListenable: artistListenable,
                            builder: (context, artistVal, _) {
                              final titleText = titleVal.text.trim().isEmpty
                                  ? song.title
                                  : titleVal.text.trim();
                              final artistText = artistVal.text.trim().isEmpty
                                  ? song.artist
                                  : artistVal.text.trim();
                              return Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.36),
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.14),
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      titleText,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        height: 1.25,
                                        shadows: [
                                          Shadow(
                                            color: Colors.black54,
                                            blurRadius: 8,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      artistText,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: preset.accentColor,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ],
                  ),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: coverSize * 0.65,
                        height: 3.5,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: 0.42,
                            child: Container(
                              decoration: BoxDecoration(
                                color: preset.accentColor,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StoryBackdropPainter extends CustomPainter {
  final List<Color> colors;
  final Color accentColor;
  final Offset orb1;
  final Offset orb2;
  final bool isMinimalLines;

  _StoryBackdropPainter({
    required this.colors,
    required this.accentColor,
    required this.orb1,
    required this.orb2,
    required this.isMinimalLines,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    final glow1 = Paint()
      ..shader = RadialGradient(
        colors: [
          accentColor.withValues(alpha: isMinimalLines ? 0.14 : 0.42),
          accentColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: orb1, radius: size.width * 0.68));
    canvas.drawCircle(orb1, size.width * 0.68, glow1);

    final glow2 = Paint()
      ..shader = RadialGradient(
        colors: [
          colors[1].withValues(alpha: 0.55),
          colors[1].withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: orb2, radius: size.width * 0.62));
    canvas.drawCircle(orb2, size.width * 0.62, glow2);

    if (isMinimalLines) {
      final linePaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.05)
        ..strokeWidth = 1.0;
      for (double i = -size.height; i < size.width + size.height; i += 28) {
        canvas.drawLine(
          Offset(i, 0),
          Offset(i - size.height * 0.35, size.height),
          linePaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StoryBackdropPainter oldDelegate) {
    return oldDelegate.orb1 != orb1 ||
        oldDelegate.orb2 != orb2 ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.colors != colors ||
        oldDelegate.isMinimalLines != isMinimalLines;
  }
}
