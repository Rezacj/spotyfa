import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/providers/transfer_providers.dart';
import 'package:spotyfa/presentation/screens/equalizer/equalizer_screen.dart';
import 'package:spotyfa/presentation/screens/permission/permission_screen.dart';
import 'package:spotyfa/presentation/screens/settings/local_transfer_screen.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';
import 'package:spotyfa/presentation/widgets/sleep_timer_custom_dialog.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _isScanning = false;
  bool _isImporting = false;

  Future<void> _rescanLibrary() async {
    if (_isScanning) return;
    setState(() => _isScanning = true);
    final isEn = ref.read(settingsProvider).localeCode == 'en';

    try {
      final songs = await ref
          .read(musicRepositoryProvider)
          .syncDeviceSongs(force: true);
      ref.invalidate(songsListProvider);
      ref.invalidate(artistsListProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? '${songs.length} songs found in your library.'
                : '${songs.length} آهنگ در کتابخانه بررسی و به‌روزرسانی شد.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not scan storage. Please check audio permission.'
                : 'امکان اسکن حافظه وجود ندارد. دسترسی صدا را بررسی کنید.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  Future<void> _importLocalFiles() async {
    if (_isImporting) return;
    setState(() => _isImporting = true);
    final isEn = ref.read(settingsProvider).localeCode == 'en';

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: true,
      );
      if (result == null || result.files.isEmpty) {
        return;
      }

      final paths = result.files
          .map((f) => f.path)
          .whereType<String>()
          .toList();

      final addedCount = await ref
          .read(musicRepositoryProvider)
          .importLocalAudioFiles(paths);
      ref.invalidate(songsListProvider);
      ref.invalidate(artistsListProvider);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            addedCount > 0
                ? (isEn
                      ? '$addedCount new song(s) added to library.'
                      : '$addedCount آهنگ جدید به کتابخانه اضافه شد.')
                : (isEn
                      ? 'Selected files are already in your library.'
                      : 'فایل‌های انتخاب‌شده از قبل در کتابخانه وجود دارند.'),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not import selected audio files.'
                : 'امکان افزودن فایل‌های انتخاب‌شده وجود ندارد.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      try {
        await FilePicker.platform.clearTemporaryFiles();
      } catch (_) {}
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _openCustomSleepTimer({
    required bool isEn,
    int? activeMinutes,
  }) async {
    final isCustomActive =
        activeMinutes != null &&
        !kSleepTimerPresetMinutes.contains(activeMinutes);
    final minutes = await showCustomSleepTimerDialog(
      context,
      isEn: isEn,
      initialMinutes: isCustomActive ? activeMinutes : null,
    );
    if (!mounted || minutes == null) return;
    ref.read(playerNotifierProvider.notifier).setSleepTimer(minutes);
  }

  Future<void> _editUserName() async {
    final settings = ref.read(settingsProvider);
    final isEn = settings.localeCode == 'en';

    final updated = await showDialog<String>(
      context: context,
      builder: (_) => _EditUserNameDialog(
        initialName: settings.userName,
        isEn: isEn,
      ),
    );

    if (!mounted || updated == null || updated.isEmpty) return;

    try {
      await ref.read(settingsProvider.notifier).setUserName(updated);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not save your name. Please try again.'
                : 'امکان ذخیره نام وجود ندارد. لطفاً دوباره تلاش کنید.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _openLocalTransferScreen() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const LocalTransferScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final sleepRemaining = ref.watch(
      playerNotifierProvider.select((s) => s.sleepRemaining),
    );
    final transferHosting = ref.watch(
      localTransferNotifierProvider.select((s) => s.isHosting),
    );
    final songsCount = ref.watch(songsListProvider).valueOrNull?.length ?? 0;
    final albumsCount = ref.watch(albumsListProvider).valueOrNull?.length ?? 0;
    final isEn = settings.localeCode == 'en';
    final isCustomTimerActive =
        settings.sleepTimerMinutes != null &&
        !kSleepTimerPresetMinutes.contains(settings.sleepTimerMinutes);
    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: responsive.isDesktop ? 820 : 680,
          ),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              responsive.horizontalPadding,
              compact ? 12 : 16,
              responsive.horizontalPadding,
              responsive.bottomClearance,
            ),
            children: [
              Text(
                isEn ? 'Settings' : 'تنظیمات',
                style: compact
                    ? AppTextStyles.titleLarge.copyWith(fontSize: 20)
                    : AppTextStyles.displayMedium,
              ),
              const SizedBox(height: 4),
              Text(
                isEn
                    ? 'Customize playback, sound, and library'
                    : 'شخصی‌سازی صدا، پخش و کتابخانه موسیقی',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: 20),

              // Audio & Playback
              _sectionTitle(isEn ? 'Audio & Playback' : 'صدا و پخش'),
              _cardContainer([
                ListTile(
                  leading: const Icon(
                    Icons.equalizer_rounded,
                    color: AppColors.primary,
                  ),
                  title: Text(
                    isEn ? 'Equalizer & Sound Effects' : 'اکولایزر و تنظیم صدا',
                    style: AppTextStyles.titleMedium,
                  ),
                  subtitle: Text(
                    _buildEqualizerSummary(settings, isEn),
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  trailing: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const EqualizerScreen(),
                      ),
                    );
                  },
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.bedtime_outlined,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                isEn ? 'Sleep Timer' : 'تایمر خواب',
                                style: AppTextStyles.titleMedium,
                              ),
                            ],
                          ),
                          if (sleepRemaining != null)
                            Text(
                              isEn
                                  ? '${sleepRemaining.inMinutes + 1} min left'
                                  : '${sleepRemaining.inMinutes + 1} دقیقه باقی‌مانده',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ...([null, 15, 30, 45, 60].map((mins) {
                              final selected =
                                  settings.sleepTimerMinutes == mins;
                              return Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: 8,
                                ),
                                child: ChoiceChip(
                                  label: Text(
                                    mins == null
                                        ? (isEn ? 'Off' : 'خاموش')
                                        : (isEn ? '$mins min' : '$mins دقیقه'),
                                  ),
                                  selected: selected,
                                  selectedColor: AppColors.primary,
                                  backgroundColor: AppColors.surfaceElevated,
                                  side: const BorderSide(
                                    color: AppColors.border,
                                  ),
                                  labelStyle: TextStyle(
                                    color: selected
                                        ? Colors.black
                                        : AppColors.textSecondary,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    fontSize: 12,
                                  ),
                                  onSelected: (_) {
                                    ref
                                        .read(playerNotifierProvider.notifier)
                                        .setSleepTimer(mins);
                                  },
                                ),
                              );
                            }).toList()),
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 8),
                              child: ChoiceChip(
                                label: Text(isEn ? 'Custom' : 'زمان دلخواه'),
                                selected: isCustomTimerActive,
                                selectedColor: AppColors.primary,
                                backgroundColor: AppColors.surfaceElevated,
                                side: const BorderSide(color: AppColors.border),
                                labelStyle: TextStyle(
                                  color: isCustomTimerActive
                                      ? Colors.black
                                      : AppColors.textSecondary,
                                  fontWeight: isCustomTimerActive
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  fontSize: 12,
                                ),
                                onSelected: (_) => _openCustomSleepTimer(
                                  isEn: isEn,
                                  activeMinutes: settings.sleepTimerMinutes,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.volume_up_rounded,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                isEn ? 'Playback Volume' : 'میزان صدای پخش',
                                style: AppTextStyles.titleMedium,
                              ),
                            ],
                          ),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              '${(settings.playbackVolume * 100).round()}%',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Slider(
                          value: settings.playbackVolume.clamp(0.0, 1.0),
                          min: 0.0,
                          max: 1.0,
                          onChanged: (val) {
                            ref
                                .read(settingsProvider.notifier)
                                .setPlaybackVolume(val);
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 20),

              // Local Music Transfer Section
              _sectionTitle(
                isEn ? 'Local Music Transfer' : 'انتقال موسیقی در شبکه محلی',
              ),
              _cardContainer([
                ListTile(
                  key: const ValueKey('settings_local_transfer_tile'),
                  leading: Icon(
                    Icons.wifi_tethering_rounded,
                    color: transferHosting
                        ? AppColors.primary
                        : AppColors.primary,
                  ),
                  title: Text(
                    isEn ? 'Find Devices' : 'یافتن دستگاه‌ها',
                    style: AppTextStyles.titleMedium,
                  ),
                  subtitle: Text(
                    isEn
                        ? 'Send or receive music directly over local Wi-Fi'
                        : 'ارسال یا دریافت مستقیم آهنگ بین دو دستگاه روی یک وای‌فای',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      isEn ? 'Open' : 'شروع',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  onTap: _openLocalTransferScreen,
                ),
              ]),
              const SizedBox(height: 20),

              // Library
              _sectionTitle(isEn ? 'Music Library' : 'کتابخانه موسیقی'),
              _cardContainer([
                ListTile(
                  leading: const Icon(
                    Icons.refresh_rounded,
                    color: AppColors.primary,
                  ),
                  title: Text(
                    isEn ? 'Rescan Device Music' : 'اسکن مجدد حافظه',
                    style: AppTextStyles.titleMedium,
                  ),
                  subtitle: Text(
                    isEn
                        ? 'Find newly added or removed audio files'
                        : 'جستجوی آهنگ‌های جدید یا حذف موارد پاک‌شده',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  trailing: _isScanning
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        )
                      : const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 16,
                          color: AppColors.textSecondary,
                        ),
                  onTap: _isScanning ? null : _rescanLibrary,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.audio_file_outlined,
                    color: AppColors.primary,
                  ),
                  title: Text(
                    isEn ? 'Import Audio Files' : 'افزودن فایل صوتی از حافظه',
                    style: AppTextStyles.titleMedium,
                  ),
                  subtitle: Text(
                    isEn
                        ? 'Add MP3, WAV, FLAC, M4A, or OGG files'
                        : 'انتخاب مستقیم آهنگ‌ها بدون کپی اضافی',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  trailing: _isImporting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        )
                      : const Icon(
                          Icons.add_circle_outline_rounded,
                          size: 20,
                          color: AppColors.primary,
                        ),
                  onTap: _isImporting ? null : _importLocalFiles,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.library_music_outlined,
                    color: AppColors.textSecondary,
                  ),
                  title: Text(
                    isEn ? 'Library Overview' : 'محتوای کتابخانه',
                    style: AppTextStyles.titleMedium,
                  ),
                  trailing: Text(
                    isEn
                        ? '$songsCount songs • $albumsCount albums'
                        : '$songsCount آهنگ • $albumsCount آلبوم',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 20),

              // Appearance & Language
              _sectionTitle(isEn ? 'Appearance & Language' : 'ظاهر و زبان'),
              _cardContainer([
                SwitchListTile(
                  secondary: const Icon(
                    Icons.blur_on_rounded,
                    color: AppColors.primary,
                  ),
                  title: Text(
                    isEn ? 'Glass Effect' : 'افکت شیشه‌ای',
                    style: AppTextStyles.titleMedium,
                  ),
                  subtitle: Text(
                    isEn
                        ? 'Frosted navigation bar and mini player only'
                        : 'فقط نوار ناوبری و پخش‌کننده کوچک',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  activeThumbColor: AppColors.primary,
                  value: settings.glassEffectEnabled,
                  onChanged: (val) {
                    ref
                        .read(settingsProvider.notifier)
                        .setGlassEffectEnabled(val);
                  },
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.language_rounded,
                            color: AppColors.primary,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            isEn ? 'App Language' : 'زبان برنامه',
                            style: AppTextStyles.titleMedium,
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _langChip(
                            label: 'فارسی',
                            selected: settings.localeCode == 'fa',
                            onTap: () => ref
                                .read(settingsProvider.notifier)
                                .setLocaleCode('fa'),
                          ),
                          const SizedBox(width: 8),
                          _langChip(
                            label: 'English',
                            selected: settings.localeCode == 'en',
                            onTap: () => ref
                                .read(settingsProvider.notifier)
                                .setLocaleCode('en'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 20),

              // Profile & About
              _sectionTitle(isEn ? 'Profile & Info' : 'حساب و اطلاعات'),
              _cardContainer([
                ListTile(
                  leading: const Icon(
                    Icons.person_outline_rounded,
                    color: AppColors.primary,
                  ),
                  title: Text(
                    isEn ? 'Display Name' : 'نام نمایشی',
                    style: AppTextStyles.titleMedium,
                  ),
                  trailing: Text(
                    settings.userName.isNotEmpty
                        ? settings.userName
                        : (isEn ? 'Set Name' : 'تنظیم نام'),
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onTap: _editUserName,
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(
                    Icons.verified_user_outlined,
                    color: AppColors.textSecondary,
                  ),
                  title: Text(
                    isEn ? 'Audio Permissions' : 'مدیریت مجوزهای دسترسی',
                    style: AppTextStyles.titleMedium,
                  ),
                  trailing: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 16,
                    color: AppColors.textSecondary,
                  ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const PermissionScreen(),
                      ),
                    );
                  },
                ),
              ]),
              const SizedBox(height: 28),
              Center(
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    'SpotyFa Music Player V1.0',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _buildEqualizerSummary(dynamic settings, bool isEn) {
    final parts = <String>[];
    if (settings.bassEnabled) {
      final level = settings.bassLevel as double;
      final prefix = level > 0 ? '+' : '';
      parts.add(
        isEn
            ? 'Bass $prefix${level.toStringAsFixed(0)} dB'
            : 'باس $prefix${level.toStringAsFixed(0)} dB',
      );
    }
    if (settings.vocalClarityEnabled) {
      parts.add(isEn ? 'Vocal Clarity ON' : 'شفافیت صدا روشن');
    }
    if (parts.isEmpty) {
      return isEn
          ? '5-band EQ, Bass Boost & Vocal Clarity'
          : 'اکولایزر، باس و شفاف‌سازی صدای خواننده';
    }
    return parts.join(' • ');
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, right: 4, left: 4),
      child: Text(
        title,
        style: AppTextStyles.bodySmall.copyWith(
          color: AppColors.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _cardContainer(List<Widget> children) {
    return GlassContainer(
      solidColor: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: Column(children: children),
    );
  }

  Widget _langChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(
            color: selected ? Colors.black : AppColors.textSecondary,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _EditUserNameDialog extends StatefulWidget {
  final String initialName;
  final bool isEn;

  const _EditUserNameDialog({required this.initialName, required this.isEn});

  @override
  State<_EditUserNameDialog> createState() => _EditUserNameDialogState();
}

class _EditUserNameDialogState extends State<_EditUserNameDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() {
        _errorText = widget.isEn
            ? 'Please enter your name.'
            : 'لطفاً نام خود را وارد کنید.';
      });
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return GlassDialog(
      title: Text(
        widget.isEn ? 'Your Name' : 'نام شما',
        style: AppTextStyles.titleLarge,
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        onChanged: (_) {
          if (_errorText != null) {
            setState(() => _errorText = null);
          }
        },
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: widget.isEn ? 'Enter your name' : 'نام خود را بنویسید...',
          hintStyle: const TextStyle(color: AppColors.textMuted),
          errorText: _errorText,
          filled: true,
          fillColor: AppColors.surface,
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
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            widget.isEn ? 'Cancel' : 'انصراف',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.black,
          ),
          onPressed: _submit,
          child: Text(widget.isEn ? 'Save' : 'ذخیره'),
        ),
      ],
    );
  }
}
