import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:spotyfa/core/audio/lyrics_service.dart';
import 'package:spotyfa/core/constants/app_constants.dart';
import 'package:spotyfa/core/platform/platform_capabilities.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/core/utils/time_formatter.dart';
import 'package:spotyfa/data/datasources/local/audio_player_service.dart';
import 'package:spotyfa/data/datasources/local/shared_prefs_service.dart';
import 'package:spotyfa/data/models/album_model.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/providers/transfer_providers.dart';
import 'package:spotyfa/presentation/providers/windows_library_providers.dart';
import 'package:spotyfa/presentation/screens/desktop/windows_onboarding_screen.dart';
import 'package:spotyfa/presentation/screens/player/story_share_screen.dart';
import 'package:spotyfa/presentation/screens/settings/local_transfer_screen.dart';
import 'package:spotyfa/presentation/widgets/sleep_timer_custom_dialog.dart';

const Color _desktopBg = Color(0xFF0B1110);
const Color _desktopBorder = Color(0x24FFFFFF);
const Color _desktopAccent = AppColors.primary;

/// Defers disposal until a closed dialog route has finished its reverse
/// transition so its TextField never rebuilds against a disposed controller.
void _disposeDialogControllers(List<ChangeNotifier> controllers) {
  unawaited(
    Future<void>.delayed(const Duration(milliseconds: 450), () {
      for (final controller in controllers) {
        controller.dispose();
      }
    }),
  );
}

class _DesktopGlassSurface extends StatelessWidget {
  final Widget child;
  final bool glassEnabled;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final bool emphasized;

  const _DesktopGlassSurface({
    required this.child,
    required this.glassEnabled,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.padding,
    this.emphasized = false,
  });

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      gradient: glassEnabled
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: emphasized
                  ? const [Color(0xDD222C29), Color(0xDD131A18)]
                  : const [Color(0xCC1C2422), Color(0xCC0F1513)],
            )
          : LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: emphasized
                  ? const [Color(0xFF1A2320), Color(0xFF101614)]
                  : const [Color(0xFF151C1A), Color(0xFF0D1211)],
            ),
      borderRadius: borderRadius,
      border: Border.all(color: _desktopBorder),
      boxShadow: const [
        BoxShadow(
          color: Color(0x66000000),
          blurRadius: 22,
          offset: Offset(0, 10),
        ),
        BoxShadow(
          color: Color(0x22000000),
          blurRadius: 5,
          offset: Offset(0, 2),
        ),
      ],
    );

    Widget content = Container(
      padding: padding,
      decoration: decoration,
      clipBehavior: Clip.antiAlias,
      child: child,
    );
    if (glassEnabled) {
      content = ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: content,
        ),
      );
    }
    return content;
  }
}

class _DesktopGlassBlurSurface extends StatelessWidget {
  final Widget child;
  final bool glassEnabled;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;

  const _DesktopGlassBlurSurface({
    required this.child,
    required this.glassEnabled,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final body = Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: glassEnabled
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xCC1D2623), Color(0xCC0F1513)],
              )
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF161E1B), Color(0xFF0B100F)],
              ),
        borderRadius: borderRadius,
        border: Border.all(color: _desktopBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
    if (!glassEnabled) return body;
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: body,
      ),
    );
  }
}

class WindowsDesktopShell extends ConsumerStatefulWidget {
  const WindowsDesktopShell({super.key});

  @override
  ConsumerState<WindowsDesktopShell> createState() =>
      _WindowsDesktopShellState();
}

class _WindowsDesktopShellState extends ConsumerState<WindowsDesktopShell> {
  static const MethodChannel _shellChannel = MethodChannel(
    'com.spotyfa.app/windows_shell',
  );

  final FocusNode _searchFocusNode = FocusNode();
  final TextEditingController _searchController = TextEditingController();
  int _pageIndex = 0;
  bool _showNowPlaying = false;
  bool _shortcutHelpOpen = false;

  @override
  void initState() {
    super.initState();
    _shellChannel.setMethodCallHandler(_handleShellCall);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final startupPaths = ref.read(windowsStartupPathsProvider);
      if (startupPaths.isNotEmpty) {
        unawaited(_handleDroppedPaths(startupPaths));
      }
    });
  }

  @override
  void dispose() {
    _shellChannel.setMethodCallHandler(null);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<dynamic> _handleShellCall(MethodCall call) async {
    if (call.method == 'filesDropped') {
      final raw = call.arguments;
      final paths = <String>[];
      if (raw is List) {
        for (final item in raw) {
          if (item is String && item.trim().isNotEmpty) paths.add(item);
        }
      }
      if (paths.isNotEmpty) {
        unawaited(_handleDroppedPaths(paths));
      }
    }
    return null;
  }

  bool _isEditingText() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  Future<void> _handleDroppedPaths(List<String> paths) async {
    if (paths.isEmpty) return;
    final isEn = ref.read(settingsProvider).localeCode == 'en';
    final settings = ref.read(settingsProvider);
    final configured = settings.musicFolderPath?.trim();
    final hasFolder = configured != null && configured.isNotEmpty;

    if (!hasFolder &&
        paths.length == 1 &&
        FileSystemEntity.typeSync(paths.first) ==
            FileSystemEntityType.directory) {
      await ref
          .read(settingsProvider.notifier)
          .setMusicFolderPath(paths.first);
      await ref.read(windowsLibraryScanProvider.notifier).rescan();
      if (!mounted) return;
      _showDesktopSnack(
        isEn
            ? 'Music folder set and library scanned.'
            : 'پوشه موسیقی تنظیم و کتابخانه اسکن شد.',
      );
      return;
    }

    final imported = await ref
        .read(windowsLibraryScanProvider.notifier)
        .importPaths(paths);
    if (!mounted) return;
    _showDesktopSnack(
      imported > 0
          ? (isEn
                ? '$imported audio file(s) added to your library.'
                : '$imported فایل صوتی به کتابخانه اضافه شد.')
          : (isEn
                ? 'No supported MP3/WAV files were found in the dropped item.'
                : 'فایل MP3/WAV پشتیبانی‌شده‌ای در موارد رهاشده پیدا نشد.'),
    );
  }

  void _showDesktopSnack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: error ? AppColors.error : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _chooseMusicFolder() async {
    final isEn = ref.read(settingsProvider).localeCode == 'en';
    final current = ref.read(settingsProvider).musicFolderPath;
    String? selected;
    try {
      selected = await FilePicker.platform.getDirectoryPath(
        dialogTitle: isEn ? 'Choose Music Folder' : 'انتخاب پوشه موسیقی',
        initialDirectory:
            current != null &&
                current.trim().isNotEmpty &&
                Directory(current).existsSync()
            ? current
            : null,
        lockParentWindow: true,
      );
    } catch (error) {
      if (!mounted) return;
      _showDesktopSnack(
        isEn
            ? 'Could not open the folder picker: $error'
            : 'امکان باز کردن انتخابگر پوشه وجود ندارد: $error',
        error: true,
      );
      return;
    }
    if (selected == null || selected.trim().isEmpty) return;
    final path = selected.trim();
    if (!Directory(path).existsSync()) {
      if (!mounted) return;
      _showDesktopSnack(
        isEn
            ? 'The selected folder is not accessible.'
            : 'پوشه انتخاب‌شده قابل دسترسی نیست.',
        error: true,
      );
      return;
    }
    await ref.read(settingsProvider.notifier).setMusicFolderPath(path);
    await ref.read(windowsLibraryScanProvider.notifier).rescan();
    if (!mounted) return;
    _showDesktopSnack(
      isEn
          ? 'Music folder updated and library rescanned.'
          : 'پوشه موسیقی تغییر کرد و کتابخانه دوباره اسکن شد.',
    );
  }

  Future<void> _rescanLibrary() async {
    final isEn = ref.read(settingsProvider).localeCode == 'en';
    final count = await ref
        .read(windowsLibraryScanProvider.notifier)
        .rescan();
    if (!mounted) return;
    _showDesktopSnack(
      isEn
          ? 'Library refreshed: $count songs.'
          : 'کتابخانه به‌روزرسانی شد: $count آهنگ.',
    );
  }

  Future<void> _importAudioFiles() async {
    final isEn = ref.read(settingsProvider).localeCode == 'en';
    try {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: isEn ? 'Add Music Files' : 'افزودن فایل‌های موسیقی',
        type: FileType.custom,
        allowedExtensions: windowsSupportedAudioExtensions,
        allowMultiple: true,
        lockParentWindow: true,
      );
      if (result == null) return;
      final paths = result.files
          .map((f) => f.path)
          .whereType<String>()
          .toList();
      if (paths.isEmpty) return;
      final imported = await ref
          .read(windowsLibraryScanProvider.notifier)
          .importPaths(paths);
      if (!mounted) return;
      _showDesktopSnack(
        imported > 0
            ? (isEn
                  ? '$imported file(s) added to your library.'
                  : '$imported فایل به کتابخانه اضافه شد.')
            : (isEn
                  ? 'Selected files are already in the library.'
                  : 'فایل‌های انتخاب‌شده از قبل در کتابخانه هستند.'),
      );
    } catch (error) {
      if (!mounted) return;
      _showDesktopSnack(
        isEn
            ? 'Could not import files: $error'
            : 'امکان افزودن فایل‌ها وجود ندارد: $error',
        error: true,
      );
    }
  }

  Future<void> _exitApplication() async {
    try {
      await ref.read(sharedPrefsServiceProvider).flushPendingWrites();
      await ref.read(playerNotifierProvider.notifier).flushPlaybackPosition();
      await ref.read(audioPlayerServiceProvider).pause();
    } catch (_) {}
    await SystemNavigator.pop();
  }

  Future<void> _onGlobalKeyEvent(KeyEvent event, bool isEn) async {
    if (event is! KeyDownEvent) return;
    final control = HardwareKeyboard.instance.logicalKeysPressed.contains(
      LogicalKeyboardKey.controlLeft,
    ) || HardwareKeyboard.instance.logicalKeysPressed.contains(
      LogicalKeyboardKey.controlRight,
    );
    final key = event.logicalKey;
    if (control && key == LogicalKeyboardKey.keyF) {
      _focusSearch();
      return;
    }
    if (control && key == LogicalKeyboardKey.keyQ) {
      await _exitApplication();
      return;
    }
    if (control && key == LogicalKeyboardKey.keyN) {
      await showDesktopCreatePlaylistDialog(context, ref, isEn: isEn);
      return;
    }
    if (control && key == LogicalKeyboardKey.keyO) {
      await _chooseMusicFolder();
      return;
    }
    if (key == LogicalKeyboardKey.f1) {
      _showShortcutsDialog(isEn);
      return;
    }
    if (key == LogicalKeyboardKey.space && !_isEditingText()) {
      await ref.read(playerNotifierProvider.notifier).playPause();
      return;
    }
    if (key == LogicalKeyboardKey.escape && _showNowPlaying) {
      setState(() => _showNowPlaying = false);
    }
  }

  void _focusSearch() {
    setState(() {
      _showNowPlaying = false;
      _pageIndex = 1;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _searchFocusNode.requestFocus();
      _searchController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _searchController.text.length,
      );
    });
  }

  void _showShortcutsDialog(bool isEn) {
    if (_shortcutHelpOpen) return;
    _shortcutHelpOpen = true;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161E1C),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: _desktopBorder),
        ),
        title: Row(
          children: [
            const Icon(Icons.keyboard_rounded, color: _desktopAccent),
            const SizedBox(width: 10),
            Text(
              isEn ? 'Keyboard Shortcuts' : 'میانبرهای صفحه‌کلید',
              style: AppTextStyles.titleLarge,
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _shortcutRow('Space', isEn ? 'Play / Pause' : 'پخش / توقف'),
              _shortcutRow('Ctrl + F', isEn ? 'Focus search' : 'جستجو'),
              _shortcutRow('Ctrl + N', isEn ? 'New playlist' : 'پلی‌لیست جدید'),
              _shortcutRow(
                'Ctrl + O',
                isEn ? 'Change music folder' : 'تغییر پوشه موسیقی',
              ),
              _shortcutRow('Ctrl + Q', isEn ? 'Exit SpotyFa' : 'خروج از برنامه'),
              _shortcutRow('F1', isEn ? 'Show shortcuts' : 'نمایش میانبرها'),
              _shortcutRow(
                isEn ? '↑ / ↓ / Enter' : '↑ / ↓ / Enter',
                isEn
                    ? 'Navigate and play in song table'
                    : 'پیمایش و پخش در جدول آهنگ‌ها',
              ),
              _shortcutRow(
                isEn ? 'Click / Right click' : 'کلیک / راست‌کلیک',
                isEn
                    ? 'Play song / open song actions'
                    : 'پخش آهنگ / باز کردن منوی آهنگ',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _shortcutHelpOpen = false;
            },
            child: Text(isEn ? 'Close' : 'بستن'),
          ),
        ],
      ),
    ).whenComplete(() => _shortcutHelpOpen = false);
  }

  Widget _shortcutRow(String keys, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            constraints: const BoxConstraints(minWidth: 112),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1412),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _desktopBorder),
            ),
            child: Text(
              keys,
              style: AppTextStyles.caption.copyWith(
                color: Colors.white,
                fontFamily: 'Consolas',
              ),
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(label, style: AppTextStyles.bodyMedium)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final glassEnabled = ref.watch(
      settingsProvider.select((s) => s.glassEffectEnabled),
    );
    ref.listen(
      localTransferNotifierProvider.select((s) => s.pendingIncomingOffer),
      (previous, offer) {
        if (offer != null && offer != previous && mounted) {
          final isEn = ref.read(settingsProvider).localeCode == 'en';
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => IncomingTransferApprovalDialog(
              offer: offer,
              isEn: isEn,
              onAccept: () {
                ref
                    .read(localTransferNotifierProvider.notifier)
                    .respondToOffer(offer.sessionId, accept: true);
                Navigator.of(ctx).pop();
              },
              onDecline: () {
                ref
                    .read(localTransferNotifierProvider.notifier)
                    .respondToOffer(offer.sessionId, accept: false);
                Navigator.of(ctx).pop();
              },
            ),
          );
        }
      },
    );
    const navItems = [
      (
        icon: Icons.home_rounded,
        labelEn: 'Home',
        labelFa: 'خانه',
      ),
      (
        icon: Icons.search_rounded,
        labelEn: 'Search',
        labelFa: 'جستجو',
      ),
      (
        icon: Icons.library_music_rounded,
        labelEn: 'Your Library',
        labelFa: 'کتابخانه شما',
      ),
      (
        icon: Icons.album_rounded,
        labelEn: 'Albums',
        labelFa: 'آلبوم‌ها',
      ),
      (
        icon: Icons.people_alt_rounded,
        labelEn: 'Artists',
        labelFa: 'هنرمندان',
      ),
      (
        icon: Icons.queue_music_rounded,
        labelEn: 'Playlists',
        labelFa: 'پلی‌لیست‌ها',
      ),
      (
        icon: Icons.favorite_rounded,
        labelEn: 'Favorites',
        labelFa: 'علاقه‌مندی‌ها',
      ),
      (
        icon: Icons.history_rounded,
        labelEn: 'Recently Played',
        labelFa: 'اخیراً پخش‌شده',
      ),
      (
        icon: Icons.settings_rounded,
        labelEn: 'Settings',
        labelFa: 'تنظیمات',
      ),
    ];

    final title = _showNowPlaying
        ? (isEn ? 'Now Playing' : 'در حال پخش')
        : _pageIndex == 0
        ? (isEn ? 'Music Library' : 'کتابخانه موسیقی')
        : (isEn ? navItems[_pageIndex].labelEn : navItems[_pageIndex].labelFa);

    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        unawaited(_onGlobalKeyEvent(event, isEn));
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: _desktopBg,
        body: WindowsDesktopBackdrop(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compactSidebar = constraints.maxWidth < 1060;
              return Row(
                children: [
                  _buildSidebar(
                    isEn: isEn,
                    glassEnabled: glassEnabled,
                    compact: compactSidebar,
                    items: navItems,
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        _buildTopBar(
                          isEn: isEn,
                          glassEnabled: glassEnabled,
                          title: title,
                          onBackToLibrary: _showNowPlaying
                              ? () => setState(() => _showNowPlaying = false)
                              : null,
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
                            child: _buildCurrentPage(isEn, glassEnabled),
                          ),
                        ),
                        _DesktopMiniPlayer(
                          isEn: isEn,
                          glassEnabled: glassEnabled,
                          onOpenNowPlaying: () =>
                              setState(() => _showNowPlaying = true),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSidebar({
    required bool isEn,
    required bool glassEnabled,
    required bool compact,
    required List<({IconData icon, String labelEn, String labelFa})> items,
  }) {
    final width = compact ? 78.0 : 238.0;
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 6, 12),
        child: _DesktopGlassBlurSurface(
          glassEnabled: glassEnabled,
          borderRadius: BorderRadius.circular(24),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 14,
            vertical: 18,
          ),
          child: Column(
            crossAxisAlignment: compact
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: compact
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/app_icon.png',
                      width: 38,
                      height: 38,
                      fit: BoxFit.contain,
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SpotyFa',
                            style: AppTextStyles.titleMedium.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'Desktop',
                            style: AppTextStyles.caption.copyWith(
                              color: _desktopAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 22),
              Expanded(
                child: ListView.separated(
                  padding: EdgeInsets.zero,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 4),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final selected = !_showNowPlaying && _pageIndex == index;
                    final label = isEn ? item.labelEn : item.labelFa;
                    final content = Tooltip(
                      message: compact ? label : '',
                      waitDuration: const Duration(milliseconds: 450),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => setState(() {
                          _showNowPlaying = false;
                          _pageIndex = index;
                        }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 0 : 12,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? _desktopAccent.withValues(alpha: 0.16)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected
                                  ? _desktopAccent.withValues(alpha: 0.4)
                                  : Colors.transparent,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: compact
                                ? MainAxisAlignment.center
                                : MainAxisAlignment.start,
                            children: [
                              Icon(
                                item.icon,
                                size: 20,
                                color: selected
                                    ? _desktopAccent
                                    : AppColors.textSecondary,
                              ),
                              if (!compact) ...[
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      color: selected
                                          ? Colors.white
                                          : AppColors.textSecondary,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                    return content;
                  },
                ),
              ),
              if (!compact) ...[
                const SizedBox(height: 8),
                _SidebarNowPlayingCard(
                  isEn: isEn,
                  onTap: () => setState(() => _showNowPlaying = true),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar({
    required bool isEn,
    required bool glassEnabled,
    required String title,
    VoidCallback? onBackToLibrary,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      child: Row(
        children: [
          if (onBackToLibrary != null)
            IconButton(
              onPressed: onBackToLibrary,
              tooltip: isEn ? 'Back' : 'بازگشت',
              icon: const Icon(Icons.arrow_back_rounded),
              color: Colors.white,
            ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.titleLarge.copyWith(fontSize: 21),
            ),
          ),
          const SizedBox(width: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, minWidth: 180),
            child: Container(
              height: 42,
              decoration: BoxDecoration(
                gradient: glassEnabled
                    ? const LinearGradient(
                        colors: [Color(0xCC1C2522), Color(0xCC101614)],
                      )
                    : const LinearGradient(
                        colors: [Color(0xFF171F1D), Color(0xFF0D1311)],
                      ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _desktopBorder),
              ),
              child: TextField(
                focusNode: _searchFocusNode,
                controller: _searchController,
                onChanged: (value) {
                  ref.read(searchQueryProvider.notifier).state = value;
                  if (_pageIndex != 1 || _showNowPlaying) {
                    setState(() {
                      _showNowPlaying = false;
                      _pageIndex = 1;
                    });
                  }
                },
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: InputDecoration(
                  hintText: isEn
                      ? 'Search songs, artists, albums, playlists...'
                      : 'جستجوی آهنگ، هنرمند، آلبوم، پلی‌لیست...',
                  hintStyle: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 19,
                    color: AppColors.textSecondary,
                  ),
                  suffixIcon: _searchController.text.isEmpty
                      ? const Padding(
                          padding: EdgeInsetsDirectional.only(end: 10),
                          child: Center(
                            child: Text(
                              'Ctrl + F',
                              style: TextStyle(
                                fontSize: 10,
                                color: AppColors.textMuted,
                                fontFamily: 'Consolas',
                              ),
                            ),
                          ),
                        )
                      : IconButton(
                          icon: const Icon(Icons.close_rounded, size: 17),
                          color: AppColors.textSecondary,
                          onPressed: () {
                            _searchController.clear();
                            ref.read(searchQueryProvider.notifier).state = '';
                          },
                        ),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 11),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: () => _showShortcutsDialog(isEn),
            tooltip: isEn ? 'Keyboard shortcuts (F1)' : 'میانبرها (F1)',
            icon: const Icon(Icons.keyboard_alt_outlined, size: 20),
            color: AppColors.textSecondary,
          ),
        ],
      ),
    );
  }

  Widget _buildCurrentPage(bool isEn, bool glassEnabled) {
    if (_showNowPlaying) {
      return WindowsDesktopNowPlayingPage(
        isEn: isEn,
        glassEnabled: glassEnabled,
        onOpenEqualizer: _openEqualizer,
        onOpenSleepTimer: () => _showDesktopSleepTimer(isEn),
      );
    }
    switch (_pageIndex) {
      case 0:
        return _DesktopHomePage(
          isEn: isEn,
          glassEnabled: glassEnabled,
          onOpenNowPlaying: () => setState(() => _showNowPlaying = true),
          onOpenSettings: () => setState(() {
            _showNowPlaying = false;
            _pageIndex = 8;
          }),
        );
      case 1:
        return _DesktopSearchPage(isEn: isEn, glassEnabled: glassEnabled);
      case 2:
        return _DesktopLibraryPage(
          isEn: isEn,
          glassEnabled: glassEnabled,
          onRescan: _rescanLibrary,
          onImport: _importAudioFiles,
          onChangeFolder: _chooseMusicFolder,
        );
      case 3:
        return _DesktopAlbumsPage(isEn: isEn, glassEnabled: glassEnabled);
      case 4:
        return _DesktopArtistsPage(isEn: isEn, glassEnabled: glassEnabled);
      case 5:
        return _DesktopPlaylistsPage(isEn: isEn, glassEnabled: glassEnabled);
      case 6:
        return _DesktopFavoritesPage(isEn: isEn, glassEnabled: glassEnabled);
      case 7:
        return _DesktopRecentlyPlayedPage(
          isEn: isEn,
          glassEnabled: glassEnabled,
        );
      default:
        return _DesktopSettingsPage(
          isEn: isEn,
          glassEnabled: glassEnabled,
          onChooseFolder: _chooseMusicFolder,
          onRescan: _rescanLibrary,
          onImport: _importAudioFiles,
          onOpenEqualizer: _openEqualizer,
          onShowShortcuts: () => _showShortcutsDialog(isEn),
        );
    }
  }

  void _openEqualizer() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WindowsDesktopEqualizerPage(
          isEn: ref.read(settingsProvider).localeCode == 'en',
        ),
      ),
    );
  }

  Future<void> _showDesktopSleepTimer(bool isEn) async {
    final activeMinutes = ref.read(settingsProvider).sleepTimerMinutes;
    final notifier = ref.read(playerNotifierProvider.notifier);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161E1C),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: _desktopBorder),
        ),
        title: Row(
          children: [
            const Icon(Icons.bedtime_outlined, color: _desktopAccent),
            const SizedBox(width: 10),
            Text(
              isEn ? 'Sleep Timer' : 'تایمر خواب',
              style: AppTextStyles.titleLarge,
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ...([null, ...kSleepTimerPresetMinutes].map((minutes) {
                final selected = activeMinutes == minutes;
                return ChoiceChip(
                  label: Text(
                    minutes == null
                        ? (isEn ? 'Off' : 'خاموش')
                        : (isEn ? '$minutes min' : '$minutes دقیقه'),
                  ),
                  selected: selected,
                  selectedColor: _desktopAccent,
                  backgroundColor: const Color(0xFF202A27),
                  side: const BorderSide(color: _desktopBorder),
                  labelStyle: TextStyle(
                    color: selected ? Colors.black : Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                  onSelected: (_) {
                    notifier.setSleepTimer(minutes);
                    Navigator.of(ctx).pop();
                  },
                );
              }).toList()),
              ChoiceChip(
                label: Text(isEn ? 'Custom' : 'زمان دلخواه'),
                selected:
                    activeMinutes != null &&
                    !kSleepTimerPresetMinutes.contains(activeMinutes),
                selectedColor: _desktopAccent,
                backgroundColor: const Color(0xFF202A27),
                side: const BorderSide(color: _desktopBorder),
                labelStyle: TextStyle(
                  color:
                      activeMinutes != null &&
                          !kSleepTimerPresetMinutes.contains(activeMinutes)
                      ? Colors.black
                      : Colors.white,
                  fontWeight: FontWeight.w700,
                ),
                onSelected: (_) async {
                  final minutes = await showCustomSleepTimerDialog(
                    ctx,
                    isEn: isEn,
                    initialMinutes:
                        activeMinutes != null &&
                            !kSleepTimerPresetMinutes.contains(activeMinutes)
                        ? activeMinutes
                        : null,
                  );
                  if (minutes == null || !ctx.mounted) return;
                  notifier.setSleepTimer(minutes);
                  Navigator.of(ctx).pop();
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isEn ? 'Close' : 'بستن'),
          ),
        ],
      ),
    );
  }
}

class _SidebarNowPlayingCard extends ConsumerWidget {
  final bool isEn;
  final VoidCallback onTap;

  const _SidebarNowPlayingCard({required this.isEn, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(
      playerNotifierProvider.select((s) => s.currentSong),
    );
    final playing = ref.watch(
      playerNotifierProvider.select((s) => s.isPlaying),
    );
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0x80141C1A),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _desktopBorder),
        ),
        child: Row(
          children: [
            if (song != null)
              ArtworkCache.buildArtwork(
                song.audioId,
                uri: song.uri,
                title: song.title,
                artist: song.artist,
                quality: ArtworkQuality.thumbnail,
                size: 42,
                borderRadius: 10,
              )
            else
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFF0D1312),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.music_note_rounded,
                  color: AppColors.textMuted,
                  size: 20,
                ),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song?.title ?? (isEn ? 'Nothing playing' : 'در حال پخش نیست'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    song?.artist ??
                        (isEn ? 'Open player' : 'باز کردن پخش‌کننده'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              playing ? Icons.graphic_eq_rounded : Icons.chevron_right_rounded,
              color: playing ? _desktopAccent : AppColors.textMuted,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Reusable desktop song table
// ---------------------------------------------------------------------------

class _DesktopSongTable extends ConsumerStatefulWidget {
  final List<SongModel> songs;
  final String? emptyMessage;
  final Future<void> Function(SongModel song)? onRemove;
  final String? removeLabel;
  final Future<void> Function(int oldIndex, int newIndex)? onMove;
  final bool preserveOrder;

  const _DesktopSongTable({
    required this.songs,
    this.emptyMessage,
    this.onRemove,
    this.removeLabel,
    this.onMove,
    this.preserveOrder = false,
  });

  @override
  ConsumerState<_DesktopSongTable> createState() => _DesktopSongTableState();
}

class _DesktopSongTableState extends ConsumerState<_DesktopSongTable> {
  final FocusNode _focusNode = FocusNode();
  final Set<int> _selectedIds = {};
  String _sortColumn = 'title';
  bool _sortAscending = true;
  int? _anchorIndex;
  int? _lastPlayedAudioId;
  DateTime? _lastPlaybackTapAt;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  List<SongModel> get _sortedSongs {
    final list = [...widget.songs];
    if (widget.preserveOrder) return list;
    int compare(SongModel a, SongModel b) {
      int result;
      switch (_sortColumn) {
        case 'artist':
          result = a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
          break;
        case 'album':
          result = a.album.toLowerCase().compareTo(b.album.toLowerCase());
          break;
        case 'duration':
          result = a.duration.compareTo(b.duration);
          break;
        case '#':
          result = a.audioId.compareTo(b.audioId);
          break;
        default:
          result = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      }
      return _sortAscending ? result : -result;
    }

    list.sort(compare);
    return list;
  }

  void _toggleSort(String column) {
    setState(() {
      if (_sortColumn == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = column;
        _sortAscending = true;
      }
    });
  }

  bool get _ctrlDown => HardwareKeyboard.instance.logicalKeysPressed.contains(
    LogicalKeyboardKey.controlLeft,
  ) || HardwareKeyboard.instance.logicalKeysPressed.contains(
    LogicalKeyboardKey.controlRight,
  );

  bool get _shiftDown => HardwareKeyboard.instance.logicalKeysPressed.contains(
    LogicalKeyboardKey.shiftLeft,
  ) || HardwareKeyboard.instance.logicalKeysPressed.contains(
    LogicalKeyboardKey.shiftRight,
  );

  void _selectSong(int index, SongModel song) {
    final songs = _sortedSongs;
    setState(() {
      if (_shiftDown && _anchorIndex != null) {
        final start = _anchorIndex! < index ? _anchorIndex! : index;
        final end = _anchorIndex! > index ? _anchorIndex! : index;
        for (var i = start; i <= end && i < songs.length; i++) {
          _selectedIds.add(songs[i].audioId);
        }
      } else if (_ctrlDown) {
        if (!_selectedIds.remove(song.audioId)) {
          _selectedIds.add(song.audioId);
        }
        _anchorIndex = index;
      } else {
        _selectedIds
          ..clear()
          ..add(song.audioId);
        _anchorIndex = index;
      }
    });
  }

  Future<void> _playSong(SongModel song, List<SongModel> queue) async {
    await ref
        .read(playerNotifierProvider.notifier)
        .playSong(song, playlist: queue);
  }

  void _playFromRow(SongModel song, List<SongModel> queue) {
    final now = DateTime.now();
    final lastTapAt = _lastPlaybackTapAt;
    if (_lastPlayedAudioId == song.audioId &&
        lastTapAt != null &&
        now.difference(lastTapAt) < const Duration(milliseconds: 350)) {
      return;
    }
    _lastPlayedAudioId = song.audioId;
    _lastPlaybackTapAt = now;
    unawaited(_playSong(song, queue));
  }

  List<SongModel> get _selectedSongs {
    final songs = _sortedSongs;
    return songs
        .where((s) => _selectedIds.contains(s.audioId))
        .toList(growable: false);
  }

  Future<void> _addSelectionToQueue() async {
    final notifier = ref.read(playerNotifierProvider.notifier);
    for (final song in _selectedSongs) {
      await notifier.addToQueue(song);
    }
    if (!mounted) return;
    _snack('Added to queue.');
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _openAddToPlaylist(List<SongModel> songs) async {
    final isEn = ref.read(settingsProvider).localeCode == 'en';
    await showDesktopAddToPlaylistDialog(context, ref, songs, isEn: isEn);
  }

  Future<void> _toggleFavorite(SongModel song) async {
    await ref
        .read(playerNotifierProvider.notifier)
        .toggleFavoriteForSong(song.audioId);
  }

  Future<void> _removeSongFromLibrary(SongModel song) async {
    final repo = ref.read(musicRepositoryProvider);
    await repo.removeSongFromLibrary(song.audioId);
    await ref
        .read(playerNotifierProvider.notifier)
        .removeDeletedSongFromQueue(song.audioId);
    ref.invalidate(songsListProvider);
    ref.invalidate(favoriteSongsProvider);
    ref.invalidate(artistsListProvider);
    ref.invalidate(albumsListProvider);
    if (!mounted) return;
    _snack('Removed from library.');
  }

  Future<void> _showContextMenuAt(
    Offset globalPosition,
    SongModel song,
    List<SongModel> queue,
    int index,
  ) async {
    final isEn = ref.read(settingsProvider).localeCode == 'en';
    final overlay = Overlay.of(context).context.findRenderObject();
    final size = overlay is RenderBox ? overlay.size : const Size(1200, 800);
    final result = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPosition.dx.clamp(0, size.width - 210).toDouble(),
        globalPosition.dy.clamp(0, size.height - 290).toDouble(),
        size.width - globalPosition.dx,
        size.height - globalPosition.dy,
      ),
      color: const Color(0xFF18211E),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: _desktopBorder),
      ),
      items: [
        PopupMenuItem(
          value: 'play',
          child: Text(isEn ? 'Play' : 'پخش'),
        ),
        PopupMenuItem(
          value: 'queue',
          child: Text(isEn ? 'Add to Queue' : 'افزودن به صف'),
        ),
        PopupMenuItem(
          value: 'playlist',
          child: Text(
            isEn ? 'Add to Playlist...' : 'افزودن به پلی‌لیست...',
          ),
        ),
        PopupMenuItem(
          value: 'favorite',
          child: Text(
            song.isFavorite
                ? (isEn ? 'Remove Favorite' : 'حذف از علاقه‌مندی‌ها')
                : (isEn ? 'Add to Favorites' : 'افزودن به علاقه‌مندی‌ها'),
          ),
        ),
        if (widget.onMove != null && index >= 0) ...[
          PopupMenuItem(
            value: 'move_up',
            enabled: index > 0,
            child: Text(isEn ? 'Move Up' : 'انتقال به بالا'),
          ),
          PopupMenuItem(
            value: 'move_down',
            enabled: index < queue.length - 1,
            child: Text(isEn ? 'Move Down' : 'انتقال به پایین'),
          ),
        ],
        if (widget.onRemove != null && index >= 0)
          PopupMenuItem(
            value: 'remove_custom',
            child: Text(
              widget.removeLabel ?? (isEn ? 'Remove' : 'حذف'),
            ),
          ),
        PopupMenuItem(
          value: 'remove_library',
          child: Text(
            isEn ? 'Remove from Library' : 'حذف از کتابخانه',
            style: const TextStyle(color: AppColors.error),
          ),
        ),
      ],
    );
    if (!mounted || result == null) return;
    final selection = _selectedSongs.isEmpty ? [song] : _selectedSongs;
    switch (result) {
      case 'play':
        await _playSong(song, queue);
        break;
      case 'queue':
        final notifier = ref.read(playerNotifierProvider.notifier);
        for (final item in selection) {
          await notifier.addToQueue(item);
        }
        if (mounted) _snack('Added to queue.');
        break;
      case 'playlist':
        await _openAddToPlaylist(selection);
        break;
      case 'favorite':
        await _toggleFavorite(song);
        break;
      case 'move_up':
        if (widget.onMove != null) await widget.onMove!(index, index - 1);
        break;
      case 'move_down':
        if (widget.onMove != null) await widget.onMove!(index, index + 1);
        break;
      case 'remove_custom':
        if (widget.onRemove != null) await widget.onRemove!(song);
        break;
      case 'remove_library':
        for (final item in selection) {
          await _removeSongFromLibrary(item);
        }
        break;
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final songs = _sortedSongs;
    if (songs.isEmpty) return KeyEventResult.ignored;
    final currentIndex = songs.indexWhere(
      (s) => _selectedIds.contains(s.audioId),
    );
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      final next = currentIndex < 0
          ? 0
          : (currentIndex + 1).clamp(0, songs.length - 1).toInt();
      _selectSong(next, songs[next]);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final prev = currentIndex < 0
          ? 0
          : (currentIndex - 1).clamp(0, songs.length - 1).toInt();
      _selectSong(prev, songs[prev]);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter &&
        currentIndex >= 0 &&
        currentIndex < songs.length) {
      unawaited(_playSong(songs[currentIndex], songs));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final songs = _sortedSongs;
    if (widget.songs.isEmpty) {
      return Center(
        child: Text(
          widget.emptyMessage ?? 'No songs in this view.',
          style: AppTextStyles.bodyMedium,
          textAlign: TextAlign.center,
        ),
      );
    }
    final selected = _selectedSongs;
    return Focus(
      focusNode: _focusNode,
      onKeyEvent: _handleKey,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 760;
          final showAlbum = !compact;
          return Column(
            children: [
              if (selected.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          selected.isEmpty
                              ? ''
                              : '${selected.length} selected',
                          style: AppTextStyles.caption.copyWith(
                            color: _desktopAccent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (selected.isNotEmpty) ...[
                        TextButton.icon(
                          onPressed: () => _playSong(selected.first, songs),
                          icon: const Icon(Icons.play_arrow_rounded, size: 17),
                          label: const Text('Play'),
                        ),
                        TextButton.icon(
                          onPressed: _addSelectionToQueue,
                          icon: const Icon(
                            Icons.queue_music_rounded,
                            size: 17,
                          ),
                          label: const Text('Queue'),
                        ),
                        TextButton.icon(
                          onPressed: () => _openAddToPlaylist(selected),
                          icon: const Icon(Icons.playlist_add_rounded, size: 17),
                          label: const Text('Playlist'),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              _buildHeader(compact, showAlbum),
              const Divider(height: 1, color: _desktopBorder),
              Expanded(
                child: Material(
                  color: Colors.transparent,
                  child: ListView.builder(
                    itemCount: songs.length,
                    itemExtent: 54,
                    itemBuilder: (context, index) {
                      final song = songs[index];
                      final selected = _selectedIds.contains(song.audioId);
                      final current = ref.watch(
                        playerNotifierProvider.select(
                          (s) => s.currentSong?.audioId == song.audioId,
                        ),
                      );
                      final playing = ref.watch(
                        playerNotifierProvider.select((s) => s.isPlaying),
                      );
                      return _DesktopSongRow(
                        index: index,
                        song: song,
                        selected: selected,
                        current: current,
                        playing: playing,
                        compact: compact,
                        showAlbum: showAlbum,
                        onTap: () {
                          _focusNode.requestFocus();
                          final multiSelect = _ctrlDown || _shiftDown;
                          _selectSong(index, song);
                          if (!multiSelect) {
                            _playFromRow(song, songs);
                          }
                        },
                        onSecondaryTap: (details) {
                          if (!_selectedIds.contains(song.audioId)) {
                            _selectSong(index, song);
                          }
                          unawaited(
                            _showContextMenuAt(
                              details.globalPosition,
                              song,
                              songs,
                              index,
                            ),
                          );
                        },
                        onFavorite: () => _toggleFavorite(song),
                        onShowActions: (globalPosition) => _showContextMenuAt(
                          globalPosition,
                          song,
                          songs,
                          index,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader(bool compact, bool showAlbum) {
    Widget cell(String label, String column, {double? width}) {
      final active = _sortColumn == column;
      final widget = InkWell(
        onTap: () => _toggleSort(column),
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  color: active ? _desktopAccent : AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                ),
              ),
              if (active)
                Icon(
                  _sortAscending
                      ? Icons.arrow_drop_up_rounded
                      : Icons.arrow_drop_down_rounded,
                  size: 16,
                  color: _desktopAccent,
                ),
            ],
          ),
        ),
      );
      if (width != null) return SizedBox(width: width, child: widget);
      return widget;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          const SizedBox(width: 38),
          const SizedBox(width: 54),
          Expanded(flex: 4, child: cell('Title', 'title')),
          if (!compact)
            Expanded(flex: 2, child: cell('Artist', 'artist')),
          if (showAlbum) Expanded(flex: 2, child: cell('Album', 'album')),
          if (!compact) cell('Duration', 'duration', width: 78),
          const SizedBox(width: 70),
        ],
      ),
    );
  }
}

class _DesktopSongRow extends StatelessWidget {
  final int index;
  final SongModel song;
  final bool selected;
  final bool current;
  final bool playing;
  final bool compact;
  final bool showAlbum;
  final VoidCallback onTap;
  final GestureTapDownCallback onSecondaryTap;
  final VoidCallback onFavorite;
  final ValueChanged<Offset> onShowActions;

  const _DesktopSongRow({
    required this.index,
    required this.song,
    required this.selected,
    required this.current,
    required this.playing,
    required this.compact,
    required this.showAlbum,
    required this.onTap,
    required this.onSecondaryTap,
    required this.onFavorite,
    required this.onShowActions,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: onSecondaryTap,
      child: Material(
        color: selected
            ? _desktopAccent.withValues(alpha: 0.13)
            : current
            ? const Color(0x1F1DB954)
            : Colors.transparent,
        child: InkWell(
          hoverColor: Colors.white.withValues(alpha: 0.045),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 38,
                  child: current
                      ? const Icon(
                          Icons.graphic_eq_rounded,
                          size: 16,
                          color: _desktopAccent,
                        )
                      : Text(
                          '${index + 1}',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                ),
                ArtworkCache.buildArtwork(
                  song.audioId,
                  uri: song.uri,
                  title: song.title,
                  artist: song.artist,
                  quality: ArtworkQuality.thumbnail,
                  size: 40,
                  borderRadius: 9,
                ),
                const SizedBox(width: 14),
                Expanded(
                  flex: 4,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: current ? _desktopAccent : Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (compact)
                        Text(
                          '${song.artist} • ${song.album}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(fontSize: 10),
                        ),
                    ],
                  ),
                ),
                if (!compact)
                  Expanded(
                    flex: 2,
                    child: Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (showAlbum)
                  Expanded(
                    flex: 2,
                    child: Text(
                      song.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (!compact)
                  SizedBox(
                    width: 78,
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        TimeFormatter.formatMilliseconds(song.duration),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                SizedBox(
                  width: 34,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    tooltip: song.isFavorite ? 'Favorite' : 'Add favorite',
                    icon: Icon(
                      song.isFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      size: 17,
                      color: song.isFavorite
                          ? _desktopAccent
                          : AppColors.textMuted,
                    ),
                    onPressed: onFavorite,
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Builder(
                    builder: (buttonContext) => IconButton(
                      padding: EdgeInsets.zero,
                      tooltip: 'More actions',
                      icon: const Icon(
                        Icons.more_horiz_rounded,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                      onPressed: () {
                        final box =
                            buttonContext.findRenderObject() as RenderBox?;
                        final position =
                            box?.localToGlobal(Offset.zero) ?? Offset.zero;
                        onShowActions(position);
                      },
                    ),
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

// ---------------------------------------------------------------------------
// Desktop pages
// ---------------------------------------------------------------------------

class _DesktopPageHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? trailing;

  const _DesktopPageHeader({
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.displayMedium.copyWith(fontSize: 24),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: AppTextStyles.bodyMedium.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _DesktopHomePage extends ConsumerWidget {
  final bool isEn;
  final bool glassEnabled;
  final VoidCallback onOpenNowPlaying;
  final VoidCallback onOpenSettings;

  const _DesktopHomePage({
    required this.isEn,
    required this.glassEnabled,
    required this.onOpenNowPlaying,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(songsListProvider).valueOrNull ?? const [];
    final albums = ref.watch(albumsListProvider).valueOrNull ?? const [];
    final artists = ref.watch(artistsListProvider).valueOrNull ?? const [];
    final currentSong = ref.watch(
      playerNotifierProvider.select((s) => s.currentSong),
    );
    final scan = ref.watch(windowsLibraryScanProvider);
    final folderPath = ref.watch(
      settingsProvider.select((s) => s.musicFolderPath),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DesktopGlassSurface(
          glassEnabled: glassEnabled,
          emphasized: true,
          borderRadius: BorderRadius.circular(22),
          padding: const EdgeInsets.all(22),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEn ? 'Music Library' : 'کتابخانه موسیقی',
                      style: AppTextStyles.displayMedium.copyWith(fontSize: 25),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      currentSong != null
                          ? (isEn
                                ? 'Now playing: ${currentSong.title} — ${currentSong.artist}'
                                : 'در حال پخش: ${currentSong.title} — ${currentSong.artist}')
                          : (isEn
                                ? 'Your offline library is ready on this PC.'
                                : 'کتابخانه آفلاین شما روی این رایانه آماده است.'),
                      style: AppTextStyles.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _statChip(
                          Icons.music_note_rounded,
                          isEn
                              ? '${songs.length} songs'
                              : '${songs.length} آهنگ',
                        ),
                        _statChip(
                          Icons.album_rounded,
                          isEn
                              ? '${albums.length} playlists'
                              : '${albums.length} پلی‌لیست',
                        ),
                        _statChip(
                          Icons.people_alt_rounded,
                          isEn
                              ? '${artists.length} artists'
                              : '${artists.length} هنرمند',
                        ),
                        if (scan.isScanning)
                          _statChip(
                            Icons.sync_rounded,
                            isEn ? 'Scanning...' : 'در حال اسکن...',
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              if (currentSong != null)
                OutlinedButton.icon(
                  onPressed: onOpenNowPlaying,
                  icon: const Icon(Icons.open_in_full_rounded, size: 17),
                  label: Text(isEn ? 'Now Playing' : 'در حال پخش'),
                ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: onOpenSettings,
                icon: const Icon(Icons.folder_outlined, size: 17),
                label: Text(isEn ? 'Library Folder' : 'پوشه کتابخانه'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _DesktopGlassSurface(
            glassEnabled: glassEnabled,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isEn ? 'All Songs' : 'تمام آهنگ‌ها',
                        style: AppTextStyles.titleMedium.copyWith(fontSize: 15),
                      ),
                    ),
                    if (folderPath != null && folderPath.isNotEmpty)
                      Flexible(
                        child: Text(
                          folderPath,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontFamily: 'Consolas',
                            fontSize: 10,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _DesktopSongTable(
                    songs: songs,
                    emptyMessage: isEn
                        ? 'No songs yet. Open Settings or drop MP3/WAV files here to add music.'
                        : 'هنوز آهنگی نیست. از تنظیمات یا با رها کردن فایل‌های MP3/WAV موسیقی اضافه کنید.',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _statChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0x66101816),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _desktopBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: _desktopAccent),
          const SizedBox(width: 6),
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopSearchPage extends ConsumerWidget {
  final bool isEn;
  final bool glassEnabled;

  const _DesktopSearchPage({required this.isEn, required this.glassEnabled});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(searchQueryProvider).trim();
    final filteredSongs = ref.watch(filteredSongsProvider);
    final albums = ref.watch(albumsListProvider).valueOrNull ?? const [];
    final songs = ref.watch(songsListProvider).valueOrNull ?? const [];
    final q = query.toLowerCase();

    final matchingPlaylists = query.isEmpty
        ? const <AlbumModel>[]
        : albums
              .where((a) => a.name.toLowerCase().contains(q))
              .toList(growable: false);
    final artistNames = <String>{};
    for (final song in songs) {
      if (q.isNotEmpty && song.artist.toLowerCase().contains(q)) {
        artistNames.add(song.artist);
        if (artistNames.length >= 8) break;
      }
    }
    final albumNames = <String>{};
    for (final song in songs) {
      if (q.isNotEmpty && song.album.toLowerCase().contains(q)) {
        albumNames.add(song.album);
        if (albumNames.length >= 8) break;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DesktopPageHeader(
          title: isEn ? 'Search' : 'جستجو',
          subtitle: isEn
              ? 'Find songs, artists, albums and playlists in your offline library.'
              : 'آهنگ‌ها، هنرمندان، آلبوم‌ها و پلی‌لیست‌ها را در کتابخانه آفلاین پیدا کنید.',
        ),
        if (query.isNotEmpty &&
            (matchingPlaylists.isNotEmpty ||
                artistNames.isNotEmpty ||
                albumNames.isNotEmpty))
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final artist in artistNames)
                  _resultPill(Icons.person_rounded, artist),
                for (final album in albumNames)
                  _resultPill(Icons.album_rounded, album),
                for (final playlist in matchingPlaylists)
                  _resultPill(Icons.queue_music_rounded, playlist.name),
              ],
            ),
          ),
        Expanded(
          child: _DesktopGlassSurface(
            glassEnabled: glassEnabled,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: _DesktopSongTable(
              songs: query.isEmpty ? const [] : filteredSongs,
              emptyMessage: query.isEmpty
                  ? (isEn
                        ? 'Start typing to search your library. Press Ctrl+F anytime.'
                        : 'برای جستجو تایپ کنید. هر زمان Ctrl+F را بزنید.')
                  : (isEn
                        ? 'No matching songs, artists, albums or playlists.'
                        : 'نتیجه‌ای پیدا نشد.'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _resultPill(IconData icon, String label) {
    return Container(
      margin: const EdgeInsetsDirectional.only(end: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xAA141C1A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _desktopBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: _desktopAccent),
          const SizedBox(width: 7),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _DesktopLibraryPage extends ConsumerWidget {
  final bool isEn;
  final bool glassEnabled;
  final Future<void> Function() onRescan;
  final Future<void> Function() onImport;
  final Future<void> Function() onChangeFolder;

  const _DesktopLibraryPage({
    required this.isEn,
    required this.glassEnabled,
    required this.onRescan,
    required this.onImport,
    required this.onChangeFolder,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songsAsync = ref.watch(songsListProvider);
    final scan = ref.watch(windowsLibraryScanProvider);
    final folderPath = ref.watch(
      settingsProvider.select((s) => s.musicFolderPath),
    );
    final folderAvailable =
        folderPath != null &&
        folderPath.trim().isNotEmpty &&
        Directory(folderPath).existsSync();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DesktopPageHeader(
          title: isEn ? 'Your Library' : 'کتابخانه شما',
          subtitle: folderPath == null || folderPath.trim().isEmpty
              ? (isEn
                    ? 'No music folder configured. Choose a folder to build your library.'
                    : 'پوشه موسیقی تنظیم نشده است. برای ساخت کتابخانه پوشه‌ای انتخاب کنید.')
              : (folderAvailable
                    ? folderPath
                    : (isEn
                          ? 'Configured folder is missing or inaccessible: $folderPath'
                          : 'پوشه تنظیم‌شده در دسترس نیست: $folderPath')),
          trailing: Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: scan.isScanning ? null : onRescan,
                icon: scan.isScanning
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 17),
                label: Text(isEn ? 'Rescan' : 'اسکن مجدد'),
              ),
              OutlinedButton.icon(
                onPressed: scan.isImporting ? null : onImport,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: Text(isEn ? 'Add Files' : 'افزودن فایل'),
              ),
              OutlinedButton.icon(
                onPressed: scan.isScanning ? null : onChangeFolder,
                icon: const Icon(Icons.folder_open_rounded, size: 17),
                label: Text(isEn ? 'Change Folder' : 'تغییر پوشه'),
              ),
            ],
          ),
        ),
        if (scan.isScanning)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: const LinearProgressIndicator(minHeight: 5),
                ),
                const SizedBox(height: 6),
                Text(
                  isEn
                      ? 'Scanning ${scan.processedFiles} files • ${scan.songsFound} songs found'
                      : 'اسکن ${scan.processedFiles} فایل • ${scan.songsFound} آهنگ پیدا شد',
                  style: AppTextStyles.caption,
                ),
              ],
            ),
          ),
        Expanded(
          child: _DesktopGlassSurface(
            glassEnabled: glassEnabled,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: songsAsync.when(
              data: (songs) => _DesktopSongTable(
                songs: songs,
                emptyMessage: isEn
                    ? 'Your library is empty. Choose a music folder or drop MP3/WAV files here.'
                    : 'کتابخانه خالی است. پوشه موسیقی انتخاب کنید یا فایل‌های MP3/WAV را اینجا رها کنید.',
              ),
              loading: () => const Center(
                child: CircularProgressIndicator(color: _desktopAccent),
              ),
              error: (_, __) => Center(
                child: Text(
                  isEn
                      ? 'Could not load your library.'
                      : 'امکان بارگذاری کتابخانه وجود ندارد.',
                  style: AppTextStyles.bodyMedium,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DesktopAlbumsPage extends ConsumerStatefulWidget {
  final bool isEn;
  final bool glassEnabled;

  const _DesktopAlbumsPage({
    required this.isEn,
    required this.glassEnabled,
  });

  @override
  ConsumerState<_DesktopAlbumsPage> createState() => _DesktopAlbumsPageState();
}

class _DesktopAlbumsPageState extends ConsumerState<_DesktopAlbumsPage> {
  String? _selectedAlbum;

  @override
  Widget build(BuildContext context) {
    final songs = ref.watch(songsListProvider).valueOrNull ?? const [];
    final byAlbum = <String, List<SongModel>>{};
    for (final song in songs) {
      byAlbum.putIfAbsent(song.album, () => []).add(song);
    }
    final albumNames = byAlbum.keys.toList()..sort();
    final selectedSongs = _selectedAlbum == null
        ? null
        : (byAlbum[_selectedAlbum] ?? const <SongModel>[]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DesktopPageHeader(
          title: _selectedAlbum ?? (widget.isEn ? 'Albums' : 'آلبوم‌ها'),
          subtitle: widget.isEn
              ? 'Albums discovered automatically from your music metadata.'
              : 'آلبوم‌هایی که به‌صورت خودکار از اطلاعات آهنگ‌ها ساخته شده‌اند.',
          trailing: _selectedAlbum == null
              ? null
              : OutlinedButton.icon(
                  onPressed: () => setState(() => _selectedAlbum = null),
                  icon: const Icon(Icons.arrow_back_rounded, size: 17),
                  label: Text(widget.isEn ? 'All Albums' : 'همه آلبوم‌ها'),
                ),
        ),
        Expanded(
          child: selectedSongs != null
              ? _DesktopGlassSurface(
                  glassEnabled: widget.glassEnabled,
                  borderRadius: BorderRadius.circular(20),
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                  child: _DesktopSongTable(
                    songs: selectedSongs,
                    emptyMessage: widget.isEn
                        ? 'No tracks in this album.'
                        : 'آهنگی در این آلبوم نیست.',
                  ),
                )
              : albumNames.isEmpty
              ? Center(
                  child: Text(
                    widget.isEn
                        ? 'No album metadata found yet.'
                        : 'هنوز آلبومی پیدا نشده است.',
                    style: AppTextStyles.bodyMedium,
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = (constraints.maxWidth / 190)
                        .floor()
                        .clamp(2, 6)
                        .toInt();
                    return GridView.builder(
                      padding: const EdgeInsets.only(bottom: 10),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                        childAspectRatio: 0.84,
                      ),
                      itemCount: albumNames.length,
                      itemBuilder: (context, index) {
                        final name = albumNames[index];
                        final albumSongs = byAlbum[name]!;
                        final first = albumSongs.first;
                        return _DesktopAlbumCard(
                          title: name,
                          subtitle: first.artist,
                          cover: ArtworkCache.buildArtwork(
                            first.audioId,
                            uri: first.uri,
                            title: first.title,
                            artist: first.artist,
                            quality: ArtworkQuality.highRes,
                            size: 220,
                            borderRadius: 16,
                          ),
                          badge: '${albumSongs.length} tracks',
                          onTap: () => setState(() => _selectedAlbum = name),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _DesktopArtistsPage extends ConsumerStatefulWidget {
  final bool isEn;
  final bool glassEnabled;

  const _DesktopArtistsPage({
    required this.isEn,
    required this.glassEnabled,
  });

  @override
  ConsumerState<_DesktopArtistsPage> createState() =>
      _DesktopArtistsPageState();
}

class _DesktopArtistsPageState extends ConsumerState<_DesktopArtistsPage> {
  String? _selectedArtist;

  @override
  Widget build(BuildContext context) {
    final songs = ref.watch(songsListProvider).valueOrNull ?? const [];
    final byArtist = <String, List<SongModel>>{};
    for (final song in songs) {
      byArtist.putIfAbsent(song.artist, () => []).add(song);
    }
    final artistNames = byArtist.keys.toList()..sort();
    final selectedSongs = _selectedArtist == null
        ? null
        : (byArtist[_selectedArtist] ?? const <SongModel>[]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DesktopPageHeader(
          title: _selectedArtist ?? (widget.isEn ? 'Artists' : 'هنرمندان'),
          subtitle: widget.isEn
              ? 'Browse your collection by artist.'
              : 'مرور کتابخانه بر اساس هنرمند.',
          trailing: _selectedArtist == null
              ? null
              : OutlinedButton.icon(
                  onPressed: () => setState(() => _selectedArtist = null),
                  icon: const Icon(Icons.arrow_back_rounded, size: 17),
                  label: Text(widget.isEn ? 'All Artists' : 'همه هنرمندان'),
                ),
        ),
        Expanded(
          child: selectedSongs != null
              ? _DesktopGlassSurface(
                  glassEnabled: widget.glassEnabled,
                  borderRadius: BorderRadius.circular(20),
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                  child: _DesktopSongTable(songs: selectedSongs),
                )
              : artistNames.isEmpty
              ? Center(
                  child: Text(
                    widget.isEn
                        ? 'No artists found yet.'
                        : 'هنوز هنرمندی پیدا نشده است.',
                    style: AppTextStyles.bodyMedium,
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.only(bottom: 10),
                  gridDelegate:
                      const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 210,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                        childAspectRatio: 0.92,
                      ),
                  itemCount: artistNames.length,
                  itemBuilder: (context, index) {
                    final artist = artistNames[index];
                    final artistSongs = byArtist[artist]!;
                    final first = artistSongs.first;
                    return _DesktopAlbumCard(
                      title: artist,
                      subtitle: '${artistSongs.length} tracks',
                      circularCover: true,
                      cover: ArtworkCache.buildArtwork(
                        first.audioId,
                        uri: first.uri,
                        title: first.title,
                        artist: first.artist,
                        quality: ArtworkQuality.highRes,
                        size: 180,
                        borderRadius: 90,
                      ),
                      onTap: () => setState(() => _selectedArtist = artist),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _DesktopAlbumCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final Widget cover;
  final String? badge;
  final bool circularCover;
  final VoidCallback onTap;

  const _DesktopAlbumCard({
    required this.title,
    required this.subtitle,
    required this.cover,
    this.badge,
    this.circularCover = false,
    required this.onTap,
  });

  @override
  State<_DesktopAlbumCard> createState() => _DesktopAlbumCardState();
}

class _DesktopAlbumCardState extends State<_DesktopAlbumCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          transform: Matrix4.translationValues(0, _hover ? -3 : 0, 0),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: _hover
                  ? const [Color(0xFF1F2A26), Color(0xFF101614)]
                  : const [Color(0xFF161E1C), Color(0xFF0D1211)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: _hover
                  ? _desktopAccent.withValues(alpha: 0.45)
                  : _desktopBorder,
            ),
            boxShadow: _hover
                ? const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 22,
                      offset: Offset(0, 12),
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        widget.circularCover ? 999 : 16,
                      ),
                      child: widget.cover,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.badge == null
                    ? widget.subtitle
                    : '${widget.subtitle} • ${widget.badge}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(fontSize: 10),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopPlaylistsPage extends ConsumerStatefulWidget {
  final bool isEn;
  final bool glassEnabled;

  const _DesktopPlaylistsPage({
    required this.isEn,
    required this.glassEnabled,
  });

  @override
  ConsumerState<_DesktopPlaylistsPage> createState() =>
      _DesktopPlaylistsPageState();
}

class _DesktopPlaylistsPageState extends ConsumerState<_DesktopPlaylistsPage> {
  int? _selectedAlbumId;

  Future<void> _addSongsToPlaylist(AlbumModel album, List<SongModel> songs) async {
    final repo = ref.read(musicRepositoryProvider);
    for (final song in songs) {
      await repo.addSongToAlbum(album.id, song.audioId);
    }
    ref.invalidate(albumsListProvider);
  }

  Future<void> _removeSong(AlbumModel album, SongModel song) async {
    final repo = ref.read(musicRepositoryProvider);
    final latest = await repo.getAlbum(album.id) ?? album;
    latest.songIds.remove(song.audioId);
    await repo.updateAlbum(latest);
    ref.invalidate(albumsListProvider);
  }

  Future<void> _moveSong(AlbumModel album, int oldIndex, int newIndex) async {
    if (newIndex < 0 || newIndex >= album.songIds.length) return;
    final repo = ref.read(musicRepositoryProvider);
    final latest = await repo.getAlbum(album.id) ?? album;
    if (oldIndex < 0 || oldIndex >= latest.songIds.length) return;
    final id = latest.songIds.removeAt(oldIndex);
    latest.songIds.insert(newIndex, id);
    await repo.updateAlbum(latest);
    ref.invalidate(albumsListProvider);
  }

  Future<void> _renamePlaylist(AlbumModel album) async {
    final controller = TextEditingController(text: album.name);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161E1C),
        title: Text(widget.isEn ? 'Rename Playlist' : 'تغییر نام پلی‌لیست'),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(hintText: 'Playlist name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(widget.isEn ? 'Cancel' : 'انصراف'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: Text(widget.isEn ? 'Save' : 'ذخیره'),
          ),
        ],
      ),
    );
    _disposeDialogControllers([controller]);
    if (result == null || result.isEmpty) return;
    final repo = ref.read(musicRepositoryProvider);
    final latest = await repo.getAlbum(album.id) ?? album;
    latest.name = result;
    await repo.updateAlbum(latest);
    ref.invalidate(albumsListProvider);
  }

  Future<void> _deletePlaylist(AlbumModel album) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161E1C),
        title: Text(widget.isEn ? 'Delete Playlist?' : 'حذف پلی‌لیست؟'),
        content: Text(
          widget.isEn
              ? 'Remove "${album.name}"? Audio files stay on disk.'
              : 'پلی‌لیست «${album.name}» حذف شود؟ فایل‌های صوتی روی دیسک باقی می‌مانند.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(widget.isEn ? 'Cancel' : 'انصراف'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              widget.isEn ? 'Delete' : 'حذف',
              style: const TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(musicRepositoryProvider).deleteAlbum(album.id);
    ref.invalidate(albumsListProvider);
    if (mounted) setState(() => _selectedAlbumId = null);
  }

  Future<void> _showAddSongs(AlbumModel album, List<SongModel> allSongs) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final existing = album.songIds.toSet();
        final selected = <int>{};
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF161E1C),
              title: Text(
                widget.isEn
                    ? 'Add Songs to ${album.name}'
                    : 'افزودن آهنگ به ${album.name}',
              ),
              content: SizedBox(
                width: 520,
                height: 420,
                child: ListView.builder(
                  itemCount: allSongs.length,
                  itemBuilder: (context, index) {
                    final song = allSongs[index];
                    final already = existing.contains(song.audioId);
                    return CheckboxListTile(
                      value: already || selected.contains(song.audioId),
                      onChanged: already
                          ? null
                          : (value) => setDialogState(() {
                              if (value == true) {
                                selected.add(song.audioId);
                              } else {
                                selected.remove(song.audioId);
                              }
                            }),
                      title: Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(widget.isEn ? 'Cancel' : 'انصراف'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    final toAdd = allSongs
                        .where((s) => selected.contains(s.audioId))
                        .toList();
                    await _addSongsToPlaylist(album, toAdd);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  },
                  child: Text(widget.isEn ? 'Add' : 'افزودن'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final albumsAsync = ref.watch(albumsListProvider);
    final allSongs = ref.watch(songsListProvider).valueOrNull ?? const [];
    final albums = albumsAsync.valueOrNull ?? const [];
    AlbumModel? selected;
    if (_selectedAlbumId != null) {
      for (final album in albums) {
        if (album.id == _selectedAlbumId) {
          selected = album;
          break;
        }
      }
    }

    if (selected != null) {
      final ids = selected.songIds.toSet();
      final playlistSongs = <SongModel>[];
      for (final id in selected.songIds) {
        for (final song in allSongs) {
          if (song.audioId == id) {
            playlistSongs.add(song);
            break;
          }
        }
      }
      if (ids.isEmpty) playlistSongs.clear();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _DesktopPageHeader(
            title: selected.name,
            subtitle: widget.isEn
                ? '${playlistSongs.length} songs in this playlist'
                : '${playlistSongs.length} آهنگ در این پلی‌لیست',
            trailing: Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => setState(() => _selectedAlbumId = null),
                  icon: const Icon(Icons.arrow_back_rounded, size: 17),
                  label: Text(widget.isEn ? 'Playlists' : 'پلی‌لیست‌ها'),
                ),
                OutlinedButton.icon(
                  onPressed: playlistSongs.isEmpty
                      ? null
                      : () => ref
                            .read(playerNotifierProvider.notifier)
                            .playSong(playlistSongs.first, playlist: playlistSongs),
                  icon: const Icon(Icons.play_arrow_rounded, size: 17),
                  label: Text(widget.isEn ? 'Play' : 'پخش'),
                ),
                OutlinedButton.icon(
                  onPressed: playlistSongs.isEmpty
                      ? null
                      : () async {
                          final notifier = ref.read(
                            playerNotifierProvider.notifier,
                          );
                          for (final song in playlistSongs) {
                            await notifier.addToQueue(song);
                          }
                        },
                  icon: const Icon(Icons.queue_music_rounded, size: 17),
                  label: Text(widget.isEn ? 'Add to Queue' : 'افزودن به صف'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showAddSongs(selected!, allSongs),
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: Text(widget.isEn ? 'Add Songs' : 'افزودن آهنگ'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _renamePlaylist(selected!),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: Text(widget.isEn ? 'Rename' : 'تغییر نام'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _deletePlaylist(selected!),
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: Text(widget.isEn ? 'Delete' : 'حذف'),
                ),
              ],
            ),
          ),
          Expanded(
            child: _DesktopGlassSurface(
              glassEnabled: widget.glassEnabled,
              borderRadius: BorderRadius.circular(20),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: _DesktopSongTable(
                songs: playlistSongs,
                emptyMessage: widget.isEn
                    ? 'This playlist has no tracks yet. Use Add Songs.'
                    : 'این پلی‌لیست هنوز آهنگی ندارد. از «افزودن آهنگ» استفاده کنید.',
                onRemove: (song) => _removeSong(selected!, song),
                removeLabel: widget.isEn ? 'Remove from Playlist' : 'حذف از پلی‌لیست',
                onMove: (oldIndex, newIndex) =>
                    _moveSong(selected!, oldIndex, newIndex),
                preserveOrder: true,
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DesktopPageHeader(
          title: widget.isEn ? 'Playlists' : 'پلی‌لیست‌ها',
          subtitle: widget.isEn
              ? 'Create, organize and play your own offline playlists.'
              : 'پلی‌لیست‌های آفلاین خود را بسازید، مرتب کنید و پخش کنید.',
          trailing: ElevatedButton.icon(
            onPressed: () async {
              await showDesktopCreatePlaylistDialog(
                context,
                ref,
                isEn: widget.isEn,
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: _desktopAccent,
              foregroundColor: Colors.black,
            ),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(widget.isEn ? 'New Playlist' : 'پلی‌لیست جدید'),
          ),
        ),
        Expanded(
          child: albums.isEmpty
              ? Center(
                  child: Text(
                    widget.isEn
                        ? 'No playlists yet. Press Ctrl+N or use New Playlist.'
                        : 'هنوز پلی‌لیستی نیست. Ctrl+N را بزنید یا پلی‌لیست جدید بسازید.',
                    style: AppTextStyles.bodyMedium,
                  ),
                )
              : GridView.builder(
                  padding: const EdgeInsets.only(bottom: 10),
                  gridDelegate:
                      const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 220,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                        childAspectRatio: 0.92,
                      ),
                  itemCount: albums.length,
                  itemBuilder: (context, index) {
                    final album = albums[index];
                    final gradient =
                        AppColors.albumGradients[album.colorIndex %
                            AppColors.albumGradients.length];
                    return _DesktopPlaylistCard(
                      album: album,
                      gradient: gradient,
                      isEn: widget.isEn,
                      onTap: () =>
                          setState(() => _selectedAlbumId = album.id),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _DesktopPlaylistCard extends StatelessWidget {
  final AlbumModel album;
  final List<Color> gradient;
  final bool isEn;
  final VoidCallback onTap;

  const _DesktopPlaylistCard({
    required this.album,
    required this.gradient,
    required this.isEn,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradient,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: _desktopBorder),
          boxShadow: const [
            BoxShadow(
              color: Color(0x55000000),
              blurRadius: 18,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Spacer(),
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.queue_music_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.titleMedium.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              isEn
                  ? '${album.songIds.length} tracks'
                  : '${album.songIds.length} آهنگ',
              style: AppTextStyles.caption.copyWith(color: Colors.white70),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopFavoritesPage extends ConsumerWidget {
  final bool isEn;
  final bool glassEnabled;

  const _DesktopFavoritesPage({
    required this.isEn,
    required this.glassEnabled,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(favoriteSongsProvider).valueOrNull ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DesktopPageHeader(
          title: isEn ? 'Favorites' : 'علاقه‌مندی‌ها',
          subtitle: isEn
              ? 'Your favorited tracks, ready to play.'
              : 'آهنگ‌های مورد علاقه شما، آماده پخش.',
        ),
        Expanded(
          child: _DesktopGlassSurface(
            glassEnabled: glassEnabled,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: _DesktopSongTable(
              songs: songs,
              emptyMessage: isEn
                  ? 'No favorites yet. Use the heart icon on any song.'
                  : 'هنوز آهنگ مورد علاقه‌ای نیست. از آیکون قلب استفاده کنید.',
            ),
          ),
        ),
      ],
    );
  }
}

class _DesktopRecentlyPlayedPage extends ConsumerWidget {
  final bool isEn;
  final bool glassEnabled;

  const _DesktopRecentlyPlayedPage({
    required this.isEn,
    required this.glassEnabled,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(recentlyPlayedSongsProvider).valueOrNull ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DesktopPageHeader(
          title: isEn ? 'Recently Played' : 'اخیراً پخش‌شده',
          subtitle: isEn
              ? 'Jump back into the tracks you listened to recently.'
              : 'به آهنگ‌هایی که اخیراً گوش داده‌اید برگردید.',
        ),
        Expanded(
          child: _DesktopGlassSurface(
            glassEnabled: glassEnabled,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            child: _DesktopSongTable(
              songs: songs,
              emptyMessage: isEn
                  ? 'Nothing played yet. Start listening to populate this list.'
                  : 'هنوز آهنگی پخش نشده است.',
            ),
          ),
        ),
      ],
    );
  }
}

class _DesktopSettingsPage extends ConsumerWidget {
  final bool isEn;
  final bool glassEnabled;
  final Future<void> Function() onChooseFolder;
  final Future<void> Function() onRescan;
  final Future<void> Function() onImport;
  final VoidCallback onOpenEqualizer;
  final VoidCallback onShowShortcuts;

  const _DesktopSettingsPage({
    required this.isEn,
    required this.glassEnabled,
    required this.onChooseFolder,
    required this.onRescan,
    required this.onImport,
    required this.onOpenEqualizer,
    required this.onShowShortcuts,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final scan = ref.watch(windowsLibraryScanProvider);
    final transferHosting = ref.watch(
      localTransferNotifierProvider.select((s) => s.isHosting),
    );
    final songsCount = ref.watch(songsListProvider).valueOrNull?.length ?? 0;
    final folderPath = settings.musicFolderPath?.trim();
    final folderValid =
        folderPath != null &&
        folderPath.isNotEmpty &&
        Directory(folderPath).existsSync();

    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: [
        _DesktopPageHeader(
          title: isEn ? 'Settings' : 'تنظیمات',
          subtitle: isEn
              ? 'Library, appearance and playback preferences for SpotyFa Desktop.'
              : 'تنظیمات کتابخانه، ظاهر و پخش SpotyFa Desktop.',
        ),
        _settingsCard(
          title: isEn ? 'Music Library' : 'کتابخانه موسیقی',
          icon: Icons.folder_rounded,
          children: [
            _settingsRow(
              title: isEn ? 'Music Folder' : 'پوشه موسیقی',
              subtitle: folderPath == null || folderPath.isEmpty
                  ? (isEn ? 'Not selected' : 'انتخاب نشده')
                  : '$folderPath${folderValid ? '' : (isEn ? '  (missing)' : '  (در دسترس نیست)')}',
              trailing: Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: scan.isScanning ? null : onChooseFolder,
                    icon: const Icon(Icons.folder_open_rounded, size: 17),
                    label: Text(
                      isEn ? 'Change Folder' : 'تغییر پوشه',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: scan.isScanning ? null : onRescan,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: Text(isEn ? 'Rescan' : 'اسکن مجدد'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: _desktopBorder),
            _settingsRow(
              title: isEn ? 'Add Music Files' : 'افزودن فایل موسیقی',
              subtitle: isEn
                  ? 'Import MP3/WAV files into the app-managed library. You can also drag and drop files or folders onto the window.'
                  : 'فایل‌های MP3/WAV را به کتابخانه برنامه اضافه کنید. می‌توانید فایل‌ها یا پوشه‌ها را روی پنجره رها کنید.',
              trailing: OutlinedButton.icon(
                onPressed: scan.isImporting ? null : onImport,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: Text(isEn ? 'Add Files' : 'افزودن فایل'),
              ),
            ),
            const Divider(height: 1, color: _desktopBorder),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isEn
                        ? '$songsCount songs in library • Built-in Windows playback: MP3, WAV'
                        : '$songsCount آهنگ در کتابخانه • پخش داخلی ویندوز: MP3، WAV',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  if (scan.isScanning) ...[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(minHeight: 4),
                    const SizedBox(height: 6),
                    Text(
                      isEn
                          ? 'Scanning ${scan.processedFiles} files • ${scan.songsFound} songs found'
                          : 'اسکن ${scan.processedFiles} فایل • ${scan.songsFound} آهنگ پیدا شد',
                      style: AppTextStyles.caption,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _settingsCard(
          title: isEn
              ? 'Local Music Transfer'
              : 'انتقال موسیقی در شبکه محلی',
          icon: Icons.wifi_tethering_rounded,
          children: [
            _settingsRow(
              title: isEn ? 'Wi-Fi Device Transfer' : 'انتقال بین دستگاه‌های وای‌فای',
              subtitle: transferHosting
                  ? (isEn
                        ? 'Receiving mode is on. Nearby SpotyFa devices on the same Wi-Fi can discover and send music.'
                        : 'حالت دریافت روشن است. دستگاه‌های نزدیک SpotyFa روی همان وای‌فای می‌توانند شما را پیدا کرده و آهنگ ارسال کنند.')
                  : (isEn
                        ? 'Discover nearby SpotyFa devices and send or receive music on the same local Wi-Fi. No internet required.'
                        : 'دستگاه‌های نزدیک SpotyFa را پیدا کنید و روی همان وای‌فای محلی آهنگ ارسال یا دریافت کنید. بدون نیاز به اینترنت.'),
              trailing: OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const LocalTransferScreen(),
                    ),
                  );
                },
                icon: const Icon(Icons.wifi_tethering_rounded, size: 17),
                label: Text(isEn ? 'Open' : 'باز کردن'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _settingsCard(
          title: isEn ? 'Appearance & Language' : 'ظاهر و زبان',
          icon: Icons.palette_outlined,
          children: [
            _settingsRow(
              title: isEn ? 'Glass Effect' : 'افکت شیشه‌ای',
              subtitle: isEn
                  ? 'Premium frosted sidebar/player panels. Off uses coordinated opaque dark graphite.'
                  : 'پنل‌های شیشه‌ای مات برای نوار کناری و پخش‌کننده. خاموش: گرافیت تیره یکپارچه.',
              trailing: Switch(
                value: settings.glassEffectEnabled,
                activeThumbColor: _desktopAccent,
                onChanged: (value) => ref
                    .read(settingsProvider.notifier)
                    .setGlassEffectEnabled(value),
              ),
            ),
            const Divider(height: 1, color: _desktopBorder),
            _settingsRow(
              title: isEn ? 'Language' : 'زبان',
              subtitle: isEn ? 'Interface language' : 'زبان رابط کاربری',
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _langButton(
                    label: 'فارسی',
                    selected: settings.localeCode == 'fa',
                    onTap: () => ref
                        .read(settingsProvider.notifier)
                        .setLocaleCode('fa'),
                  ),
                  const SizedBox(width: 8),
                  _langButton(
                    label: 'English',
                    selected: settings.localeCode == 'en',
                    onTap: () => ref
                        .read(settingsProvider.notifier)
                        .setLocaleCode('en'),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _settingsCard(
          title: isEn ? 'Playback & Audio' : 'پخش و صدا',
          icon: Icons.graphic_eq_rounded,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isEn ? 'Playback Volume' : 'میزان صدای پخش',
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          '${(settings.playbackVolume * 100).round()}%',
                          style: AppTextStyles.caption.copyWith(
                            color: _desktopAccent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: settings.playbackVolume.clamp(0.0, 1.0).toDouble(),
                    min: 0.0,
                    max: 1.0,
                    onChanged: (val) => ref
                        .read(settingsProvider.notifier)
                        .setPlaybackVolume(val),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: _desktopBorder),
            _settingsRow(
              title: isEn ? 'Equalizer & Sound Effects' : 'اکولایزر و افکت صدا',
              subtitle: isEn
                  ? 'Hardware DSP is Android-only in this build. Open to view compatibility details.'
                  : 'پردازش DSP سخت‌افزاری در این نسخه فقط اندروید است. برای جزئیات باز کنید.',
              trailing: OutlinedButton.icon(
                onPressed: onOpenEqualizer,
                icon: const Icon(Icons.equalizer_rounded, size: 17),
                label: Text(isEn ? 'Open' : 'باز کردن'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _settingsCard(
          title: isEn ? 'Application' : 'برنامه',
          icon: Icons.tune_rounded,
          children: [
            _settingsRow(
              title: isEn ? 'Display Name' : 'نام نمایشی',
              subtitle: settings.userName.isEmpty
                  ? (isEn ? 'Not set' : 'تنظیم نشده')
                  : settings.userName,
              trailing: OutlinedButton(
                onPressed: () async {
                  final controller = TextEditingController(
                    text: settings.userName,
                  );
                  final name = await showDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: const Color(0xFF161E1C),
                      title: Text(
                        isEn ? 'Display Name' : 'نام نمایشی',
                      ),
                      content: TextField(
                        controller: controller,
                        autofocus: true,
                        style: const TextStyle(color: Colors.white),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: Text(isEn ? 'Cancel' : 'انصراف'),
                        ),
                        ElevatedButton(
                          onPressed: () =>
                              Navigator.of(ctx).pop(controller.text.trim()),
                          child: Text(isEn ? 'Save' : 'ذخیره'),
                        ),
                      ],
                    ),
                  );
                  _disposeDialogControllers([controller]);
                  if (name != null && name.isNotEmpty) {
                    await ref
                        .read(settingsProvider.notifier)
                        .setUserName(name);
                  }
                },
                child: Text(isEn ? 'Edit' : 'ویرایش'),
              ),
            ),
            const Divider(height: 1, color: _desktopBorder),
            _settingsRow(
              title: isEn ? 'Keyboard Shortcuts' : 'میانبرهای صفحه‌کلید',
              subtitle: isEn
                  ? 'Space, Ctrl+F, Ctrl+N, Ctrl+O, Ctrl+Q, F1 and table navigation.'
                  : 'Space، Ctrl+F، Ctrl+N، Ctrl+O، Ctrl+Q، F1 و پیمایش جدول.',
              trailing: OutlinedButton(
                onPressed: onShowShortcuts,
                child: Text(isEn ? 'View' : 'مشاهده'),
              ),
            ),
            const Divider(height: 1, color: _desktopBorder),
            _settingsRow(
              title: isEn ? 'About SpotyFa' : 'درباره SpotyFa',
              subtitle:
                  'SpotyFa Desktop ${AppConstants.appVersion} • Offline local music player',
              trailing: const Icon(
                Icons.verified_rounded,
                color: _desktopAccent,
                size: 20,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _langButton({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? _desktopAccent : const Color(0xFF1D2724),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _desktopBorder),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: selected ? Colors.black : Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _settingsCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        gradient: glassEnabled
            ? const LinearGradient(
                colors: [Color(0xD91A2220), Color(0xD90F1413)],
              )
            : const LinearGradient(
                colors: [Color(0xFF151C1A), Color(0xFF0D1211)],
              ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _desktopBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: _desktopAccent),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: _desktopAccent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }

  Widget _settingsRow({
    required String title,
    required String subtitle,
    required Widget trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                    fontFamily: subtitle.contains(':\\') ||
                            subtitle.contains('\\')
                        ? 'Consolas'
                        : null,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          trailing,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Persistent desktop Mini Player
// ---------------------------------------------------------------------------

class _DesktopMiniPlayer extends ConsumerWidget {
  final bool isEn;
  final bool glassEnabled;
  final VoidCallback onOpenNowPlaying;

  const _DesktopMiniPlayer({
    required this.isEn,
    required this.glassEnabled,
    required this.onOpenNowPlaying,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(
      playerNotifierProvider.select((s) => s.currentSong),
    );
    final isPlaying = ref.watch(
      playerNotifierProvider.select((s) => s.isPlaying),
    );
    final position = ref.watch(
      playerNotifierProvider.select((s) => s.position),
    );
    final duration = ref.watch(
      playerNotifierProvider.select((s) => s.duration),
    );
    final loopMode = ref.watch(
      playerNotifierProvider.select((s) => s.loopMode),
    );
    final isShuffle = ref.watch(
      playerNotifierProvider.select((s) => s.isShuffle),
    );
    final volume = ref.watch(
      settingsProvider.select((s) => s.playbackVolume),
    );
    final maxMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : (song?.duration ?? 0);
    final posMs = maxMs > 0
        ? position.inMilliseconds.clamp(0, maxMs).toDouble()
        : 0.0;
    final notifier = ref.read(playerNotifierProvider.notifier);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: SizedBox(
        height: 100,
        child: _DesktopGlassBlurSurface(
          glassEnabled: glassEnabled,
          borderRadius: BorderRadius.circular(20),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 900;
              return Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: onOpenNowPlaying,
                      child: Row(
                        children: [
                          if (song != null)
                            ArtworkCache.buildArtwork(
                              song.audioId,
                              uri: song.uri,
                              title: song.title,
                              artist: song.artist,
                              quality: ArtworkQuality.thumbnail,
                              size: 54,
                              borderRadius: 12,
                            )
                          else
                            Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                color: const Color(0xFF0D1312),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.music_note_rounded,
                                color: AppColors.textMuted,
                              ),
                            ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  song?.title ??
                                      (isEn
                                          ? 'Choose a song to begin'
                                          : 'یک آهنگ برای پخش انتخاب کنید'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  song?.artist ??
                                      (isEn
                                          ? 'SpotyFa Desktop'
                                          : 'SpotyFa Desktop'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (song != null)
                            IconButton(
                              constraints: BoxConstraints.tightFor(
                                width: 36,
                                height: 36,
                              ),
                              padding: EdgeInsets.zero,
                              tooltip: isEn ? 'Favorite' : 'علاقه‌مندی',
                              icon: Icon(
                                song.isFavorite
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                color: song.isFavorite
                                    ? _desktopAccent
                                    : AppColors.textSecondary,
                                size: 19,
                              ),
                              onPressed: () => notifier.toggleFavoriteForSong(
                                song.audioId,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 4,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  constraints: BoxConstraints.tightFor(
                                    width: 36,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  tooltip: isEn ? 'Shuffle' : 'پخش تصادفی',
                                  onPressed: song == null
                                      ? null
                                      : notifier.toggleShuffle,
                                  icon: Icon(
                                    Icons.shuffle_rounded,
                                    size: 19,
                                    color: isShuffle
                                        ? _desktopAccent
                                        : AppColors.textSecondary,
                                  ),
                                ),
                                IconButton(
                                  constraints: BoxConstraints.tightFor(
                                    width: 38,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  tooltip: isEn ? 'Previous' : 'آهنگ قبلی',
                                  onPressed: song == null
                                      ? null
                                      : notifier.previous,
                                  icon: const Icon(
                                    Icons.skip_previous_rounded,
                                    size: 26,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                GestureDetector(
                                  onTap: song == null
                                      ? null
                                      : notifier.playPause,
                                  child: Container(
                                    width: 42,
                                    height: 42,
                                    decoration: const BoxDecoration(
                                      color: _desktopAccent,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      color: Colors.black,
                                      size: 26,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  constraints: BoxConstraints.tightFor(
                                    width: 38,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  tooltip: isEn ? 'Next' : 'آهنگ بعدی',
                                  onPressed: song == null ? null : notifier.next,
                                  icon: const Icon(
                                    Icons.skip_next_rounded,
                                    size: 26,
                                    color: Colors.white,
                                  ),
                                ),
                                IconButton(
                                  constraints: BoxConstraints.tightFor(
                                    width: 36,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  tooltip: isEn ? 'Repeat' : 'تکرار',
                                  onPressed: song == null
                                      ? null
                                      : notifier.toggleLoopMode,
                                  icon: Icon(
                                    loopMode == LoopMode.one
                                        ? Icons.repeat_one_rounded
                                        : Icons.repeat_rounded,
                                    size: 19,
                                    color: loopMode != LoopMode.off
                                        ? _desktopAccent
                                        : AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            height: 24,
                            child: Row(
                              children: [
                                Text(
                                  TimeFormatter.formatDuration(position),
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 10,
                                  ),
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 3,
                                      thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 5,
                                      ),
                                      overlayShape:
                                          const RoundSliderOverlayShape(
                                            overlayRadius: 10,
                                          ),
                                    ),
                                    child: Slider(
                                      value: posMs,
                                      max: maxMs > 0 ? maxMs.toDouble() : 1,
                                      onChanged: song == null || maxMs <= 0
                                          ? null
                                          : (value) => notifier.seek(
                                              Duration(
                                                milliseconds: value.round(),
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                                Text(
                                  TimeFormatter.formatMilliseconds(maxMs),
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!narrow)
                    Expanded(
                      flex: 2,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Icon(
                            volume <= 0
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            size: 18,
                            color: AppColors.textSecondary,
                          ),
                          SizedBox(
                            width: 110,
                            height: 28,
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 3,
                                thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 5,
                                ),
                                overlayShape: const RoundSliderOverlayShape(
                                  overlayRadius: 10,
                                ),
                              ),
                              child: Slider(
                                value: volume.clamp(0.0, 1.0).toDouble(),
                                onChanged: (value) => ref
                                    .read(settingsProvider.notifier)
                                    .setPlaybackVolume(value),
                              ),
                            ),
                          ),
                          IconButton(
                            constraints: BoxConstraints.tightFor(
                              width: 36,
                              height: 36,
                            ),
                            padding: EdgeInsets.zero,
                            tooltip: isEn ? 'Queue & Now Playing' : 'صف پخش',
                            onPressed: onOpenNowPlaying,
                            icon: const Icon(
                              Icons.queue_music_rounded,
                              color: AppColors.textSecondary,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    IconButton(
                      constraints: BoxConstraints.tightFor(
                        width: 36,
                        height: 36,
                      ),
                      padding: EdgeInsets.zero,
                      tooltip: isEn ? 'Queue & Now Playing' : 'صف پخش',
                      onPressed: onOpenNowPlaying,
                      icon: const Icon(
                        Icons.queue_music_rounded,
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Dedicated desktop Now Playing page
// ---------------------------------------------------------------------------

class WindowsDesktopNowPlayingPage extends ConsumerStatefulWidget {
  final bool isEn;
  final bool glassEnabled;
  final VoidCallback onOpenEqualizer;
  final VoidCallback onOpenSleepTimer;

  const WindowsDesktopNowPlayingPage({
    super.key,
    required this.isEn,
    required this.glassEnabled,
    required this.onOpenEqualizer,
    required this.onOpenSleepTimer,
  });

  @override
  ConsumerState<WindowsDesktopNowPlayingPage> createState() =>
      _WindowsDesktopNowPlayingPageState();
}

class _WindowsDesktopNowPlayingPageState
    extends ConsumerState<WindowsDesktopNowPlayingPage> {
  int _sideTab = 0;

  @override
  Widget build(BuildContext context) {
    final song = ref.watch(
      playerNotifierProvider.select((s) => s.currentSong),
    );
    final playlist = ref.watch(
      playerNotifierProvider.select((s) => s.playlist),
    );
    final currentIndex = ref.watch(
      playerNotifierProvider.select((s) => s.currentIndex),
    );
    final playing = ref.watch(
      playerNotifierProvider.select((s) => s.isPlaying),
    );
    final position = ref.watch(
      playerNotifierProvider.select((s) => s.position),
    );
    final duration = ref.watch(
      playerNotifierProvider.select((s) => s.duration),
    );
    final shuffle = ref.watch(
      playerNotifierProvider.select((s) => s.isShuffle),
    );
    final loopMode = ref.watch(
      playerNotifierProvider.select((s) => s.loopMode),
    );
    final sleepRemaining = ref.watch(
      playerNotifierProvider.select((s) => s.sleepRemaining),
    );
    final volume = ref.watch(
      settingsProvider.select((s) => s.playbackVolume),
    );
    final notifier = ref.read(playerNotifierProvider.notifier);

    if (song == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.album_rounded,
              size: 72,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: 14),
            Text(
              widget.isEn
                  ? 'No song is playing'
                  : 'هیچ آهنگی در حال پخش نیست',
              style: AppTextStyles.titleLarge,
            ),
            const SizedBox(height: 6),
            Text(
              widget.isEn
                  ? 'Pick a song from your library to open the desktop player.'
                  : 'برای باز شدن پخش‌کننده دسکتاپ آهنگی را انتخاب کنید.',
              style: AppTextStyles.bodyMedium,
            ),
          ],
        ),
      );
    }

    final maxMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : song.duration;
    final posMs = maxMs > 0
        ? position.inMilliseconds.clamp(0, maxMs).toDouble()
        : 0.0;
    final remaining = maxMs > 0
        ? Duration(
            milliseconds: (maxMs - posMs).round().clamp(0, maxMs).toInt(),
          )
        : Duration.zero;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 6,
          child: _DesktopGlassBlurSurface(
            glassEnabled: widget.glassEnabled,
            borderRadius: BorderRadius.circular(24),
            padding: const EdgeInsets.all(24),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final artworkSize = (constraints.maxHeight * 0.58)
                    .clamp(200.0, 390.0)
                    .clamp(180.0, constraints.maxWidth * 0.7)
                    .toDouble();
                return Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: Container(
                          width: artworkSize,
                          height: artworkSize,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x88000000),
                                blurRadius: 44,
                                offset: Offset(0, 20),
                              ),
                            ],
                          ),
                          child: ArtworkCache.buildArtwork(
                            song.audioId,
                            uri: song.uri,
                            title: song.title,
                            artist: song.artist,
                            quality: ArtworkQuality.highRes,
                            size: artworkSize,
                            borderRadius: 26,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                song.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: AppTextStyles.displayMedium.copyWith(
                                  fontSize: 23,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${song.artist} • ${song.album}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: AppTextStyles.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: widget.isEn
                              ? 'Favorite'
                              : 'علاقه‌مندی',
                          onPressed: () => notifier.toggleFavoriteForSong(
                            song.audioId,
                          ),
                          icon: Icon(
                            song.isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: song.isFavorite
                                ? _desktopAccent
                                : AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            TimeFormatter.formatDuration(position),
                            style: AppTextStyles.caption,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: posMs,
                            max: maxMs > 0 ? maxMs.toDouble() : 1,
                            onChanged: maxMs <= 0
                                ? null
                                : (value) => notifier.seek(
                                    Duration(milliseconds: value.round()),
                                  ),
                          ),
                        ),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            '-${TimeFormatter.formatDuration(remaining)}',
                            style: AppTextStyles.caption,
                          ),
                        ),
                      ],
                    ),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            tooltip: widget.isEn ? 'Shuffle' : 'پخش تصادفی',
                            onPressed: notifier.toggleShuffle,
                            icon: Icon(
                              Icons.shuffle_rounded,
                              color: shuffle
                                  ? _desktopAccent
                                  : AppColors.textSecondary,
                            ),
                          ),
                          IconButton(
                            tooltip: widget.isEn ? 'Previous' : 'آهنگ قبلی',
                            onPressed: notifier.previous,
                            icon: const Icon(
                              Icons.skip_previous_rounded,
                              size: 34,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: notifier.playPause,
                            child: Container(
                              width: 66,
                              height: 66,
                              decoration: const BoxDecoration(
                                color: _desktopAccent,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Color(0x661DB954),
                                    blurRadius: 24,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                              child: Icon(
                                playing
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.black,
                                size: 36,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: widget.isEn ? 'Next' : 'آهنگ بعدی',
                            onPressed: notifier.next,
                            icon: const Icon(
                              Icons.skip_next_rounded,
                              size: 34,
                              color: Colors.white,
                            ),
                          ),
                          IconButton(
                            tooltip: widget.isEn ? 'Repeat' : 'تکرار',
                            onPressed: notifier.toggleLoopMode,
                            icon: Icon(
                              loopMode == LoopMode.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              color: loopMode != LoopMode.off
                                  ? _desktopAccent
                                  : AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          volume <= 0
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          size: 19,
                          color: AppColors.textSecondary,
                        ),
                        SizedBox(
                          width: 140,
                          child: Slider(
                            value: volume.clamp(0.0, 1.0).toDouble(),
                            onChanged: (value) => ref
                                .read(settingsProvider.notifier)
                                .setPlaybackVolume(value),
                          ),
                        ),
                        const Spacer(),
                        _nowPlayingAction(
                          icon: Icons.equalizer_rounded,
                          label: widget.isEn ? 'Equalizer' : 'اکولایزر',
                          onTap: widget.onOpenEqualizer,
                        ),
                        _nowPlayingAction(
                          icon: Icons.bedtime_outlined,
                          label: sleepRemaining != null
                              ? (widget.isEn
                                    ? '${sleepRemaining.inMinutes + 1}m'
                                    : '${sleepRemaining.inMinutes + 1}د')
                              : (widget.isEn ? 'Sleep Timer' : 'تایمر خواب'),
                          active: sleepRemaining != null,
                          onTap: widget.onOpenSleepTimer,
                        ),
                        _nowPlayingAction(
                          icon: Icons.auto_awesome_rounded,
                          label: widget.isEn ? 'Story Studio' : 'استوری',
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    StoryShareScreen(initialSong: song),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          flex: 4,
          child: _DesktopGlassSurface(
            glassEnabled: widget.glassEnabled,
            borderRadius: BorderRadius.circular(24),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _sideTabButton(
                      label: widget.isEn ? 'Queue' : 'صف پخش',
                      icon: Icons.queue_music_rounded,
                      selected: _sideTab == 0,
                      onTap: () => setState(() => _sideTab = 0),
                    ),
                    const SizedBox(width: 8),
                    _sideTabButton(
                      label: widget.isEn ? 'Lyrics' : 'متن آهنگ',
                      icon: Icons.lyrics_outlined,
                      selected: _sideTab == 1,
                      onTap: () => setState(() => _sideTab = 1),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _sideTab == 0
                      ? _DesktopQueueList(
                          songs: playlist,
                          currentIndex: currentIndex,
                          isEn: widget.isEn,
                          onSelect: notifier.skipToIndex,
                        )
                      : _DesktopLyricsPanel(song: song),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _sideTabButton({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? _desktopAccent.withValues(alpha: 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? _desktopAccent.withValues(alpha: 0.45)
                : _desktopBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected ? _desktopAccent : AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: selected ? Colors.white : AppColors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nowPlayingAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: active
                ? _desktopAccent.withValues(alpha: 0.16)
                : const Color(0x66101816),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? _desktopAccent.withValues(alpha: 0.45)
                  : _desktopBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: active ? _desktopAccent : AppColors.textSecondary,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  color: active ? _desktopAccent : AppColors.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DesktopQueueList extends ConsumerWidget {
  final List<SongModel> songs;
  final int currentIndex;
  final bool isEn;
  final Future<void> Function(int index) onSelect;

  const _DesktopQueueList({
    required this.songs,
    required this.currentIndex,
    required this.isEn,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (songs.isEmpty) {
      return Center(
        child: Text(
          isEn ? 'Queue is empty.' : 'صف پخش خالی است.',
          style: AppTextStyles.bodyMedium,
        ),
      );
    }
    return ListView.builder(
      itemCount: songs.length,
      itemBuilder: (context, index) {
        final song = songs[index];
        final current = index == currentIndex;
        return ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6),
          leading: SizedBox(
            width: 28,
            child: current
                ? const Icon(
                    Icons.graphic_eq_rounded,
                    size: 16,
                    color: _desktopAccent,
                  )
                : Text(
                    '${index + 1}',
                    style: AppTextStyles.caption,
                  ),
          ),
          title: Text(
            song.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(
              color: current ? _desktopAccent : Colors.white,
              fontWeight: current ? FontWeight.w700 : FontWeight.w500,
              fontSize: 12,
            ),
          ),
          subtitle: Text(
            song.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(fontSize: 10),
          ),
          trailing: Text(
            TimeFormatter.formatMilliseconds(song.duration),
            style: AppTextStyles.caption.copyWith(fontSize: 10),
          ),
          onTap: () => onSelect(index),
        );
      },
    );
  }
}

class _DesktopLyricsPanel extends ConsumerWidget {
  final SongModel song;

  const _DesktopLyricsPanel({required this.song});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyricsAsync = ref.watch(songLyricsProvider(song));
    final position = ref.watch(
      playerNotifierProvider.select((s) => s.position),
    );
    return lyricsAsync.when(
      loading: () => const Center(
        child: CircularProgressIndicator(color: _desktopAccent),
      ),
      error: (_, __) => const Center(
        child: Text('Lyrics unavailable.', style: AppTextStyles.bodyMedium),
      ),
      data: (lyrics) {
        if (lyrics == null || lyrics.isEmpty) {
          return Center(
            child: Text(
              'No lyrics found for this song.',
              style: AppTextStyles.bodyMedium,
              textAlign: TextAlign.center,
            ),
          );
        }
        final active = lyrics.isSynced
            ? lyrics.activeLineIndex(position)
            : -1;
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 16),
          itemCount: lyrics.lines.length,
          itemBuilder: (context, index) {
            final line = lyrics.lines[index];
            final isActive = index == active;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(
                line.text,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: isActive
                      ? _desktopAccent
                      : (index < active
                            ? AppColors.textMuted
                            : AppColors.textSecondary),
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
                  height: 1.5,
                ),
              ),
            );
          },
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Desktop Equalizer compatibility page
// ---------------------------------------------------------------------------

class WindowsDesktopEqualizerPage extends ConsumerWidget {
  final bool isEn;

  const WindowsDesktopEqualizerPage({super.key, required this.isEn});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    return Scaffold(
      backgroundColor: _desktopBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(
          isEn ? 'Equalizer & Sound Effects' : 'اکولایزر و افکت صدا',
          style: AppTextStyles.titleLarge,
        ),
      ),
      body: WindowsDesktopBackdrop(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 880),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline_rounded,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            isEn
                                ? 'Windows desktop playback currently uses the built-in MCI backend, which does not expose Android AudioEffect DSP. Presets and band values remain saved and synchronized with your Android settings, but they are not applied to Windows audio in this build.'
                                : 'پخش دسکتاپ ویندوز در حال حاضر از موتور داخلی MCI استفاده می‌کند که افکت‌های DSP اندروید را در اختیار ندارد. تنظیمات و مقادیر باندها ذخیره و با تنظیمات اندروید همگام می‌مانند، اما در این نسخه روی صدای ویندوز اعمال نمی‌شوند.',
                            style: AppTextStyles.bodyMedium.copyWith(height: 1.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141B19),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: _desktopBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Opacity(
                          opacity: 0.55,
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  isEn ? '5-Band Equalizer' : 'اکولایزر ۵ بانده',
                                  style: AppTextStyles.titleMedium,
                                ),
                              ),
                              Switch(
                                value: settings.eqEnabled,
                                onChanged: null,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Opacity(
                          opacity: 0.55,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: AppConstants.equalizerPresets.map((preset) {
                              final selected = settings.eqPreset == preset.id;
                              return Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? _desktopAccent
                                      : const Color(0xFF202A27),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: Text(
                                  isEn ? preset.titleEn : preset.titleFa,
                                  style: AppTextStyles.caption.copyWith(
                                    color: selected
                                        ? Colors.black
                                        : AppColors.textSecondary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: List.generate(5, (index) {
                            final gain = settings.eqBands.length > index
                                ? settings.eqBands[index]
                                : 0.0;
                            return Opacity(
                              opacity: 0.65,
                              child: Column(
                                children: [
                                  Text(
                                    '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(0)} dB',
                                    style: AppTextStyles.caption.copyWith(
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  SizedBox(
                                    height: 130,
                                    child: RotatedBox(
                                      quarterTurns: 3,
                                      child: SizedBox(
                                        width: 130,
                                        child: Slider(
                                          value: gain
                                              .clamp(-12.0, 12.0)
                                              .toDouble(),
                                          min: -12,
                                          max: 12,
                                          onChanged: null,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    AppConstants.eqBandLabels[index],
                                    style: AppTextStyles.caption.copyWith(
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isEn
                              ? 'Bass Boost and Vocal Clarity controls are also Android-only in this build.'
                              : 'کنترل‌های تقویت بیس و شفاف‌سازی صدا نیز در این نسخه فقط روی اندروید فعال هستند.',
                          style: AppTextStyles.caption,
                        ),
                      ),
                      TextButton(
                        onPressed: () => notifier.resetEqualizer(),
                        child: Text(
                          isEn ? 'Reset Stored Settings' : 'بازنشانی تنظیمات ذخیره‌شده',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Desktop dialogs/helpers
// ---------------------------------------------------------------------------

Future<int?> showDesktopCreatePlaylistDialog(
  BuildContext context,
  WidgetRef ref, {
  required bool isEn,
}) async {
  final controller = TextEditingController();
  final selectedColor = ValueNotifier<int>(0);
  final result = await showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF161E1C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: _desktopBorder),
      ),
      title: Text(
        isEn ? 'New Playlist' : 'پلی‌لیست جدید',
        style: AppTextStyles.titleLarge,
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('desktop_playlist_name_input'),
              controller: controller,
              autofocus: true,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: isEn ? 'Playlist name' : 'نام پلی‌لیست',
                filled: true,
                fillColor: const Color(0xFF0E1412),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              isEn ? 'Accent color' : 'رنگ پلی‌لیست',
              style: AppTextStyles.caption,
            ),
            const SizedBox(height: 8),
            ValueListenableBuilder<int>(
              valueListenable: selectedColor,
              builder: (context, colorIndex, _) => Row(
                children: List.generate(AppColors.albumGradients.length, (i) {
                  final selected = colorIndex == i;
                  return GestureDetector(
                    onTap: () => selectedColor.value = i,
                    child: Container(
                      margin: const EdgeInsetsDirectional.only(end: 10),
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: AppColors.albumGradients[i],
                        ),
                        shape: BoxShape.circle,
                        border: selected
                            ? Border.all(color: Colors.white, width: 2.5)
                            : null,
                      ),
                      child: selected
                          ? const Icon(
                              Icons.check_rounded,
                              size: 17,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  );
                }),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(isEn ? 'Cancel' : 'انصراف'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: _desktopAccent,
            foregroundColor: Colors.black,
          ),
          onPressed: () => Navigator.of(ctx).pop(selectedColor.value + 1),
          child: Text(isEn ? 'Create' : 'ایجاد'),
        ),
      ],
    ),
  );
  final name = controller.text.trim();
  _disposeDialogControllers([controller, selectedColor]);
  if (result == null || name.isEmpty) return null;
  final repo = ref.read(musicRepositoryProvider);
  final id = await repo.createAlbum(
    AlbumModel.create(name: name, colorIndex: result - 1),
  );
  ref.invalidate(albumsListProvider);
  return id;
}

Future<void> showDesktopAddToPlaylistDialog(
  BuildContext context,
  WidgetRef ref,
  List<SongModel> songs, {
  required bool isEn,
}) async {
  final albums = ref.read(albumsListProvider).valueOrNull ?? const <AlbumModel>[];
  final selectedPlaylistId = await showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF161E1C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: _desktopBorder),
      ),
      title: Text(
        isEn ? 'Add to Playlist' : 'افزودن به پلی‌لیست',
        style: AppTextStyles.titleLarge,
      ),
      content: SizedBox(
        width: 380,
        height: 300,
        child: albums.isEmpty
            ? Center(
                child: Text(
                  isEn
                      ? 'No playlists yet. Create one first.'
                      : 'هنوز پلی‌لیستی نیست؛ ابتدا یکی بسازید.',
                  style: AppTextStyles.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              )
            : ListView.builder(
                itemCount: albums.length,
                itemBuilder: (context, index) {
                  final album = albums[index];
                  return ListTile(
                    title: Text(album.name),
                    subtitle: Text(
                      isEn
                          ? '${album.songIds.length} tracks'
                          : '${album.songIds.length} آهنگ',
                    ),
                    trailing: const Icon(Icons.add_rounded, size: 18),
                    onTap: () => Navigator.of(ctx).pop(album.id),
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            final createdId = await showDesktopCreatePlaylistDialog(
              ctx,
              ref,
              isEn: isEn,
            );
            if (createdId != null && ctx.mounted) {
              Navigator.of(ctx).pop(createdId);
            }
          },
          child: Text(isEn ? 'New Playlist' : 'پلی‌لیست جدید'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(isEn ? 'Cancel' : 'انصراف'),
        ),
      ],
    ),
  );
  if (selectedPlaylistId == null) return;
  final repo = ref.read(musicRepositoryProvider);
  for (final song in songs) {
    await repo.addSongToAlbum(selectedPlaylistId, song.audioId);
  }
  ref.invalidate(albumsListProvider);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isEn
              ? '${songs.length} song(s) added to playlist.'
              : '${songs.length} آهنگ به پلی‌لیست اضافه شد.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
