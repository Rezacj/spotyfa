import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/windows_library_providers.dart';
import 'package:spotyfa/presentation/screens/desktop/windows_desktop_shell.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class WindowsDesktopBackdrop extends StatelessWidget {
  final Widget child;

  const WindowsDesktopBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0B1110),
            Color(0xFF101A17),
            Color(0xFF0A0E0E),
          ],
          stops: [0.0, 0.48, 1.0],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned(
            left: -180,
            top: -200,
            child: _AmbientGlow(
              size: 560,
              color: Color(0x261DB954),
            ),
          ),
          const Positioned(
            right: -200,
            bottom: -220,
            child: _AmbientGlow(
              size: 600,
              color: Color(0x1F0EA5A8),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _AmbientGlow extends StatelessWidget {
  final double size;
  final Color color;

  const _AmbientGlow({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}

class WindowsOnboardingScreen extends ConsumerStatefulWidget {
  final bool folderOnly;

  const WindowsOnboardingScreen({super.key, this.folderOnly = false});

  @override
  ConsumerState<WindowsOnboardingScreen> createState() =>
      _WindowsOnboardingScreenState();
}

class _WindowsOnboardingScreenState
    extends ConsumerState<WindowsOnboardingScreen> {
  final TextEditingController _nameController = TextEditingController();
  int _step = 0;
  String? _folderPath;
  String? _folderError;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsProvider);
    _nameController.text = settings.userName;
    _folderPath = settings.musicFolderPath;
    if (widget.folderOnly) _step = 1;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  bool get _folderIsValid {
    final path = _folderPath?.trim();
    return path != null && path.isNotEmpty && Directory(path).existsSync();
  }

  Future<void> _pickFolder() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _folderError = null;
    });
    try {
      final selected = await FilePicker.platform.getDirectoryPath(
        dialogTitle: 'Choose your SpotyFa Music Folder',
        initialDirectory: _folderIsValid ? _folderPath : null,
        lockParentWindow: true,
      );
      if (!mounted) return;
      if (selected != null && selected.trim().isNotEmpty) {
        final normalized = selected.trim();
        final exists = Directory(normalized).existsSync();
        setState(() {
          _folderPath = normalized;
          _folderError = exists
              ? null
              : 'This folder is no longer available or accessible.';
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _folderError = 'Could not open the Windows folder picker: $error';
      });
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _finish() async {
    if (!_folderIsValid) {
      setState(() {
        _step = 1;
        _folderError = 'Choose an existing folder before continuing.';
      });
      return;
    }
    final name = _nameController.text.trim();
    if (name.isNotEmpty) {
      await ref.read(settingsProvider.notifier).setUserName(name);
    }
    await ref
        .read(settingsProvider.notifier)
        .setMusicFolderPath(_folderPath!.trim());
    await ref.read(settingsProvider.notifier).setPermissionGranted(true);
    await ref.read(settingsProvider.notifier).setOnboardingCompleted(true);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const WindowsLoadingScreen()),
    );
  }

  void _next() {
    if (_step == 0) {
      setState(() => _step = 1);
      return;
    }
    unawaited(_finish());
  }

  void _back() {
    if (_step > 0 && !widget.folderOnly) {
      setState(() => _step = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      body: WindowsDesktopBackdrop(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: GlassContainer(
                  solidColor: const Color(0xE6161D1B),
                  borderRadius: BorderRadius.circular(28),
                  borderColor: const Color(0x33FFFFFF),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x80000000),
                      blurRadius: 48,
                      offset: Offset(0, 24),
                    ),
                  ],
                  padding: const EdgeInsets.all(36),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    child: _step == 0
                        ? _buildWelcomeStep(isEn)
                        : _buildFolderStep(isEn),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeStep(bool isEn) {
    return Column(
      key: const ValueKey('windows_onboarding_welcome'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 64,
              height: 64,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x551DB954),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Image.asset(
                'assets/app_icon.png',
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isEn
                        ? 'Welcome to SpotyFa Desktop'
                        : 'به SpotyFa Desktop خوش آمدید',
                    style: AppTextStyles.displayMedium.copyWith(fontSize: 26),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isEn
                        ? 'A native Windows music library and player.'
                        : 'کتابخانه و پخش‌کننده بومی موسیقی برای ویندوز',
                    style: AppTextStyles.bodyMedium,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 30),
        Text(
          isEn ? 'Your display name' : 'نام نمایشی شما',
          style: AppTextStyles.titleMedium,
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _nameController,
          autofocus: true,
          style: const TextStyle(color: Colors.white, fontSize: 15),
          onSubmitted: (_) => _next(),
          decoration: InputDecoration(
            hintText: isEn ? 'e.g., Alex' : 'مثلاً رضا',
            hintStyle: const TextStyle(color: AppColors.textMuted),
            filled: true,
            fillColor: const Color(0xFF0F1413),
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
        const SizedBox(height: 24),
        Text(
          isEn ? 'Language' : 'زبان',
          style: AppTextStyles.titleMedium,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _languageChip(
              label: 'فارسی',
              selected: !isEn,
              onTap: () => ref
                  .read(settingsProvider.notifier)
                  .setLocaleCode('fa'),
            ),
            const SizedBox(width: 10),
            _languageChip(
              label: 'English',
              selected: isEn,
              onTap: () => ref
                  .read(settingsProvider.notifier)
                  .setLocaleCode('en'),
            ),
          ],
        ),
        const SizedBox(height: 32),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            ElevatedButton.icon(
              key: const ValueKey('windows_onboarding_next'),
              onPressed: _next,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: Text(
                isEn ? 'Continue' : 'ادامه',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFolderStep(bool isEn) {
    final path = _folderPath?.trim();
    final hasSelection = path != null && path.isNotEmpty;
    return Column(
      key: const ValueKey('windows_onboarding_folder'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.folderOnly
              ? (isEn ? 'Music folder required' : 'انتخاب پوشه موسیقی')
              : (isEn
                    ? 'Choose your SpotyFa Music Folder'
                    : 'پوشه موسیقی SpotyFa را انتخاب کنید'),
          style: AppTextStyles.displayMedium.copyWith(fontSize: 24),
        ),
        const SizedBox(height: 10),
        Text(
          isEn
              ? 'This is the main location where SpotyFa finds and manages your local music. You can change it later in Settings.'
              : 'این پوشه محل اصلی پیدا کردن و مدیریت آهنگ‌های محلی شماست و بعداً هم از بخش تنظیمات قابل تغییر است.',
          style: AppTextStyles.bodyMedium.copyWith(height: 1.6),
        ),
        const SizedBox(height: 24),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xB30F1413),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _folderIsValid
                  ? AppColors.primary.withValues(alpha: 0.55)
                  : AppColors.border,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.folder_open_rounded,
                  color: AppColors.primary,
                  size: 26,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasSelection
                          ? (isEn ? 'Selected folder' : 'پوشه انتخاب‌شده')
                          : (isEn
                                ? 'No folder selected yet'
                                : 'هنوز پوشه‌ای انتخاب نشده'),
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      hasSelection ? path : '—',
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: Colors.white,
                        fontFamily: 'Consolas',
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                key: const ValueKey('windows_choose_music_folder'),
                onPressed: _picking ? null : _pickFolder,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.primary),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _picking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      )
                    : const Icon(Icons.folder_rounded, size: 18),
                label: Text(
                  hasSelection
                      ? (isEn ? 'Change Folder' : 'تغییر پوشه')
                      : (isEn ? 'Browse Folder' : 'انتخاب پوشه'),
                ),
              ),
            ],
          ),
        ),
        if (_folderError != null) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                color: AppColors.error,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _folderError!,
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.error,
                  ),
                ),
              ),
            ],
          ),
        ] else if (hasSelection && !_folderIsValid) ...[
          const SizedBox(height: 12),
          Text(
            isEn
                ? 'The selected folder does not exist or cannot be accessed.'
                : 'پوشه انتخاب‌شده وجود ندارد یا قابل دسترسی نیست.',
            style: AppTextStyles.caption.copyWith(color: AppColors.error),
          ),
        ],
        const SizedBox(height: 18),
        Text(
          isEn
              ? 'Supported by the built-in Windows player: MP3 and WAV. Files are scanned recursively; playlists and favorites are preserved on rescan.'
              : 'فرمت‌های پشتیبانی‌شده در پخش‌کننده داخلی ویندوز: MP3 و WAV. فایل‌ها به‌صورت بازگشتی اسکن می‌شوند و پلی‌لیست‌ها و علاقه‌مندی‌ها حفظ می‌شوند.',
          style: AppTextStyles.caption.copyWith(
            color: AppColors.textMuted,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (!widget.folderOnly)
              TextButton.icon(
                onPressed: _step > 0 ? _back : null,
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: Text(isEn ? 'Back' : 'بازگشت'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.textSecondary,
                ),
              )
            else
              const SizedBox.shrink(),
            ElevatedButton.icon(
              key: const ValueKey('windows_onboarding_finish'),
              onPressed: _folderIsValid ? () => unawaited(_finish()) : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.black,
                disabledBackgroundColor: AppColors.surfaceElevated,
                disabledForegroundColor: AppColors.textMuted,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: Text(
                isEn ? 'Finish Setup' : 'پایان راه‌اندازی',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _languageChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary
              : AppColors.surfaceElevated.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.bodySmall.copyWith(
            color: selected ? Colors.black : AppColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class WindowsLoadingScreen extends ConsumerStatefulWidget {
  const WindowsLoadingScreen({super.key});

  @override
  ConsumerState<WindowsLoadingScreen> createState() =>
      _WindowsLoadingScreenState();
}

class _WindowsLoadingScreenState extends ConsumerState<WindowsLoadingScreen> {
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    final settings = ref.read(settingsProvider);
    final folderPath = settings.musicFolderPath?.trim();
    if (folderPath == null ||
        folderPath.isEmpty ||
        !Directory(folderPath).existsSync()) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const WindowsOnboardingScreen(folderOnly: true),
        ),
      );
      return;
    }
    await ref.read(windowsLibraryScanProvider.notifier).rescan(force: true);
    if (!mounted) return;
    ref.invalidate(songsListProvider);
    ref.invalidate(artistsListProvider);
    ref.invalidate(albumsListProvider);
    ref.invalidate(favoriteSongsProvider);
    ref.invalidate(recentlyPlayedSongsProvider);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const WindowsDesktopShell()),
    );
  }

  Future<void> _chooseAnotherFolder() async {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => const WindowsOnboardingScreen(folderOnly: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final scan = ref.watch(windowsLibraryScanProvider);
    final folderPath = ref.watch(
      settingsProvider.select((s) => s.musicFolderPath),
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      body: WindowsDesktopBackdrop(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: GlassContainer(
              solidColor: const Color(0xE6161D1B),
              borderRadius: BorderRadius.circular(26),
              borderColor: const Color(0x33FFFFFF),
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.55),
                      ),
                    ),
                    child: const Icon(
                      Icons.library_music_rounded,
                      color: AppColors.primary,
                      size: 36,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    isEn
                        ? 'Building your music library'
                        : 'در حال ساخت کتابخانه موسیقی',
                    style: AppTextStyles.titleLarge.copyWith(fontSize: 22),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    folderPath ?? '',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textSecondary,
                      fontFamily: 'Consolas',
                    ),
                  ),
                  const SizedBox(height: 24),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      minHeight: 6,
                      color: AppColors.primary,
                      backgroundColor: AppColors.surfaceElevated,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isEn
                        ? '${scan.processedFiles} files checked • ${scan.songsFound} songs found'
                        : '${scan.processedFiles} فایل بررسی شد • ${scan.songsFound} آهنگ پیدا شد',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    scan.currentFile.isEmpty
                        ? (isEn
                              ? 'Preparing folders...'
                              : 'در حال آماده‌سازی پوشه‌ها...')
                        : scan.currentFile,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.caption,
                  ),
                  if (scan.error != null) ...[
                    const SizedBox(height: 18),
                    Text(
                      isEn
                          ? 'Scanning encountered an error. You can choose the folder again or continue.'
                          : 'در اسکن خطایی رخ داد. می‌توانید پوشه را دوباره انتخاب کنید یا ادامه دهید.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.error,
                      ),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: _chooseAnotherFolder,
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: Text(
                        isEn ? 'Choose Music Folder' : 'انتخاب پوشه موسیقی',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
