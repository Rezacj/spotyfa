import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../data/datasources/local/isar_service.dart';
import '../../../data/models/settings_model.dart';
import '../../providers/music_providers.dart';
import '../../providers/player_providers.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  SettingsModel? _settings;
  bool _isScanning = false;
  final TextEditingController _folderController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _folderController.dispose();
    super.dispose();
  }

  // =============================================
  // 📥 بارگذاری تنظیمات
  // =============================================
  Future<void> _loadSettings() async {
    final settings = await ref.read(isarServiceProvider).getSettings();
    if (mounted) {
      setState(() {
        _settings = settings;
      });
    }
  }

  // =============================================
  // 💾 ذخیره امن تنظیمات - همیشه آخرین کپی از Isar
  // =============================================
  Future<void> _updateSetting(void Function(SettingsModel) updater) async {
    final isarService = ref.read(isarServiceProvider);
    final settings = await isarService.getSettings();
    if (settings == null) return;

    updater(settings);
    await isarService.saveSettings(settings);

    if (mounted) {
      setState(() {
        _settings = settings;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;

    if (settings == null) {
      return const Scaffold(
        backgroundColor: AppColors.secondary,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.secondary,
      appBar: AppBar(
        backgroundColor: AppColors.secondary,
        leading: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: AppColors.textPrimary,
          ),
        ),
        title: Text('تنظیمات', style: AppTextStyles.headline4),
      ),
      body: ListView(
        padding: const EdgeInsets.only(left: 16, right: 16, bottom: 180),
        children: [
          _buildSectionTitle('پخش موسیقی'),
          _buildMusicSection(settings),
          _buildSectionTitle('کتابخانه'),
          _buildLibrarySection(settings),
          _buildSectionTitle('ظاهر'),
          _buildAppearanceSection(settings),
          _buildSectionTitle('درباره'),
          _buildAboutSection(settings),
        ],
      ),
    );
  }

  // =============================================
  // 🎵 بخش پخش موسیقی
  // =============================================
  Widget _buildMusicSection(SettingsModel settings) {
    return _buildSectionCard(
      Column(
        children: [
          // حالت تکرار
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                const Icon(
                  Icons.repeat_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 12),
                Text('حالت تکرار', style: AppTextStyles.body2),
              ],
            ),
          ),
          _buildRepeatSelector(),
          Divider(color: AppColors.surface, height: 1),
          _buildSwitchTile(
            icon: Icons.shuffle_rounded,
            label: 'پخش تصادفی پیش‌فرض',
            value: ref.watch(
              playerProvider.select((s) => s.shuffleEnabled),
            ),
            onChanged: (value) {
              ref.read(playerProvider.notifier).setShuffleEnabled(value);
              _loadSettings();
            },
          ),
          Divider(color: AppColors.surface, height: 1),
          _buildSwitchTile(
            icon: Icons.history_rounded,
            label: 'ادامه از آخرین آهنگ',
            value: settings.continueLastPlayback,
            onChanged: (value) {
              _updateSetting((s) => s.continueLastPlayback = value);
            },
          ),
        ],
      ),
    );
  }

  // =============================================
  // 🔁 انتخابگر حالت تکرار
  // =============================================
  Widget _buildRepeatSelector() {
    final repeatMode = ref.watch(playerProvider.select((s) => s.repeatMode));
    const labels = ['خاموش', 'همه', 'یکی'];

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        children: List.generate(3, (index) {
          final selected = repeatMode == index;

          return Expanded(
            child: GestureDetector(
              onTap: () {
                ref.read(playerProvider.notifier).setRepeatMode(index);
                _loadSettings();
              },
              child: Container(
                margin: EdgeInsetsDirectional.only(end: index < 2 ? 8 : 0),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: selected ? AppColors.primary : AppColors.surface,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  labels[index],
                  textAlign: TextAlign.center,
                  style: AppTextStyles.buttonSmall.copyWith(
                    color: selected
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }


  // =============================================
  // 📚 بخش کتابخانه
  // =============================================
  Widget _buildLibrarySection(SettingsModel settings) {
    return _buildSectionCard(
      Column(
        children: [
          _buildSwitchTile(
            icon: Icons.sync_rounded,
            label: 'اسکن خودکار',
            value: settings.autoScan,
            onChanged: (value) {
              _updateSetting((s) => s.autoScan = value);
            },
          ),
          Divider(color: AppColors.surface, height: 1),
          _buildActionTile(
            icon: Icons.refresh_rounded,
            label: 'اسکن دستی',
            trailing: _isScanning
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      color: AppColors.primary,
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(
                    Icons.chevron_left_rounded,
                    color: AppColors.textTertiary,
                  ),
            onTap: _isScanning ? null : _manualScan,
          ),
          Divider(color: AppColors.surface, height: 1),
          _buildSortTile(settings),
          Divider(color: AppColors.surface, height: 1),
          _buildActionTile(
            icon: Icons.folder_off_rounded,
            label: 'پوشه‌های نادیده گرفته شده',
            subtitle: settings.excludedFolders.isEmpty
                ? null
                : '${settings.excludedFolders.length} پوشه',
            trailing: const Icon(
              Icons.chevron_left_rounded,
              color: AppColors.textTertiary,
            ),
            onTap: _showExcludedFolders,
          ),
        ],
      ),
    );
  }

  // =============================================
  // 🔽 مرتب‌سازی پیش‌فرض
  // =============================================
  Widget _buildSortTile(SettingsModel settings) {
    const sortLabels = ['نام', 'خواننده', 'تاریخ'];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          const Icon(
            Icons.sort_rounded,
            size: 20,
            color: AppColors.textSecondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text('مرتب‌سازی پیش‌فرض', style: AppTextStyles.body2),
          ),
          DropdownButton<int>(
            value: settings.sortOrder.clamp(0, 2),
            dropdownColor: AppColors.elevated,
            style: AppTextStyles.body2Secondary,
            underline: const SizedBox.shrink(),
            items: List.generate(3, (index) {
              return DropdownMenuItem<int>(
                value: index,
                child: Text(sortLabels[index]),
              );
            }),
            onChanged: (value) {
              if (value != null) {
                _updateSetting((s) => s.sortOrder = value);
              }
            },
          ),
        ],
      ),
    );
  }

  // =============================================
  // 🎨 بخش ظاهر
  // =============================================
  Widget _buildAppearanceSection(SettingsModel settings) {
    return _buildSectionCard(
      Column(
        children: [
          _buildSwitchTile(
            icon: Icons.lyrics_rounded,
            label: 'نمایش متن آهنگ',
            value: settings.showLyrics,
            onChanged: (value) {
              _updateSetting((s) => s.showLyrics = value);
            },
          ),
        ],
      ),
    );
  }

  // =============================================
  // ℹ️ بخش درباره
  // =============================================
  Widget _buildAboutSection(SettingsModel settings) {
    return _buildSectionCard(
      Column(
        children: [
          _buildActionTile(
            icon: Icons.info_outline_rounded,
            label: 'نسخه برنامه',
            subtitle: AppConstants.appVersion,
            onTap: () {},
          ),
          Divider(color: AppColors.surface, height: 1),
          _buildActionTile(
            icon: Icons.privacy_tip_rounded,
            label: 'حریم خصوصی',
            trailing: const Icon(
              Icons.chevron_left_rounded,
              color: AppColors.textTertiary,
            ),
            onTap: _showPrivacy,
          ),
          Divider(color: AppColors.surface, height: 1),
          _buildActionTile(
            icon: Icons.help_outline_rounded,
            label: 'راهنما',
            trailing: const Icon(
              Icons.chevron_left_rounded,
              color: AppColors.textTertiary,
            ),
            onTap: _showHelp,
          ),
        ],
      ),
    );
  }


  // =============================================
  // 🏷️ عنوان بخش
  // =============================================
  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Text(
        title,
        style: AppTextStyles.caption,
        textAlign: TextAlign.right,
      ),
    );
  }

  // =============================================
  // 🃏 کارت بخش
  // =============================================
  Widget _buildSectionCard(Widget child) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.tertiary,
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  // =============================================
  // 🔘 آیتم سوییچ
  // =============================================
  Widget _buildSwitchTile({
    required IconData icon,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      secondary: Icon(
        icon,
        size: 20,
        color: AppColors.textSecondary,
      ),
      title: Text(label, style: AppTextStyles.body2),
      value: value,
      activeThumbColor: AppColors.primary,
      onChanged: onChanged,
    );
  }

  // =============================================
  // 👆 آیتم اکشن
  // =============================================
  Widget _buildActionTile({
    required IconData icon,
    required String label,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return ListTile(
      onTap: onTap,
      leading: Icon(
        icon,
        size: 20,
        color: AppColors.textSecondary,
      ),
      title: Text(label, style: AppTextStyles.body2),
      subtitle: subtitle != null
          ? Text(subtitle, style: AppTextStyles.caption)
          : null,
      trailing: trailing,
    );
  }

  // =============================================
  // 🔄 اسکن دستی موسیقی
  // =============================================
  Future<void> _manualScan() async {
    setState(() {
      _isScanning = true;
    });

    try {
      await ref.read(fullRescanProvider.future);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('اسکن کامل موسیقی با موفقیت انجام شد!'),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } catch (e) {
      debugPrint('Error scanning music: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('خطا در اسکن موسیقی: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isScanning = false;
        });
      }
    }
  }


  // =============================================
  // 📁 پوشه‌های نادیده گرفته شده
  // =============================================
  Future<void> _showExcludedFolders() async {
    final settings = _settings;
    if (settings == null) return;

    final folders = List<String>.from(settings.excludedFolders);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.tertiary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'پوشه‌های نادیده گرفته شده',
                      style: AppTextStyles.headline6,
                    ),
                  ),
                  Divider(color: AppColors.surface, height: 1),
                  // فیلد افزودن پوشه
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _folderController,
                            style: AppTextStyles.body2,
                            decoration: InputDecoration(
                              hintText: 'مسیر پوشه...',
                              hintStyle: AppTextStyles.body2Secondary,
                              border: InputBorder.none,
                              isDense: true,
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            final path = _folderController.text.trim();
                            if (path.isEmpty || folders.contains(path)) return;

                            _folderController.clear();
                            folders.add(path);

                            _updateSetting(
                              (s) => s.excludedFolders = List.from(folders),
                            );
                            setSheetState(() {});
                          },
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: const BoxDecoration(
                              color: AppColors.primary,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.add_rounded,
                              size: 20,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(color: AppColors.surface, height: 1),
                  // لیست پوشه‌ها
                  if (folders.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'هیچ پوشه‌ای نادیده گرفته نشده!',
                        style: AppTextStyles.body2Secondary,
                        textAlign: TextAlign.center,
                      ),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: folders.length,
                        itemBuilder: (context, index) {
                          final folder = folders[index];
                          return ListTile(
                            leading: const Icon(
                              Icons.folder_rounded,
                              size: 20,
                              color: AppColors.textSecondary,
                            ),
                            title: Text(
                              folder,
                              style: AppTextStyles.body2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: GestureDetector(
                              onTap: () {
                                folders.removeAt(index);
                                _updateSetting(
                                  (s) =>
                                      s.excludedFolders = List.from(folders),
                                );
                                setSheetState(() {});
                              },
                              child: const Icon(
                                Icons.close_rounded,
                                size: 18,
                                color: AppColors.error,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
              ),
            );
          },
        );
      },
    );
  }


  // =============================================
  // 🔒 حریم خصوصی
  // =============================================
  Future<void> _showPrivacy() async {
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.tertiary,
        title: Text('حریم خصوصی', style: AppTextStyles.headline6),
        content: Text(
          'SpotyFa یک پخش‌کننده موسیقی کاملاً آفلاین است. هیچ‌کدام از '
          'اطلاعات شما جمع‌آوری، ذخیره یا به سرور ارسال نمی‌شود. تمام '
          'آهنگ‌ها، آلبوم‌ها و تنظیمات فقط روی دستگاه شما ذخیره می‌شوند.',
          style: AppTextStyles.body2,
          textAlign: TextAlign.justify,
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

  // =============================================
  // ❓ راهنما
  // =============================================
  Future<void> _showHelp() async {
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.tertiary,
        title: Text('راهنما', style: AppTextStyles.headline6),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _helpRow('روی هر آهنگ ضربه بزنید تا پخش شود.'),
            _helpRow(
                'آهنگ بعدی و قبلی را از پنجره پخش یا نوتیفیکیشن کنترل کنید.'),
            _helpRow('با لمس آیکون قلب، آهنگ را به علاقه‌مندی‌ها اضافه کنید.'),
            _helpRow('با لمس سه نقطه، منوی آهنگ را باز کنید.'),
            _helpRow('از بخش آلبوم‌ها می‌توانید پلی‌لیست شخصی بسازید.'),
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

  Widget _helpRow(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('• ', style: AppTextStyles.body2),
          Expanded(child: Text(text, style: AppTextStyles.body2)),
        ],
      ),
    );
  }
}

