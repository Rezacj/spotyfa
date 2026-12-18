import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/screens/loading/loading_screen.dart';

class PermissionScreen extends ConsumerStatefulWidget {
  const PermissionScreen({super.key});

  @override
  ConsumerState<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends ConsumerState<PermissionScreen> {
  bool _isLoading = false;
  bool _permanentlyDenied = false;

  Future<void> _requestPermission() async {
    setState(() => _isLoading = true);

    try {
      var audioStatus = await Permission.audio.status;
      var storageStatus = await Permission.storage.status;

      if (!audioStatus.isGranted && !storageStatus.isGranted) {
        audioStatus = await Permission.audio.request();
        if (!audioStatus.isGranted) {
          storageStatus = await Permission.storage.request();
        }
      }

      final granted = audioStatus.isGranted || storageStatus.isGranted;
      final permanentlyDenied =
          audioStatus.isPermanentlyDenied && storageStatus.isPermanentlyDenied;

      // Request notification permission on Android 13+ so media controls appear
      if (granted) {
        final notifStatus = await Permission.notification.status;
        if (!notifStatus.isGranted && !notifStatus.isPermanentlyDenied) {
          await Permission.notification.request();
        }
      }

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _permanentlyDenied = !granted && permanentlyDenied;
      });

      if (granted) {
        await ref.read(settingsProvider.notifier).setPermissionGranted(true);
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const LoadingScreen()),
        );
      } else {
        final isEn = ref.read(settingsProvider).localeCode == 'en';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Audio storage permission is needed to find your songs.'
                  : 'برای نمایش آهنگ‌ها، مجوز دسترسی به فایل‌های صوتی لازم است.',
            ),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(compact ? 20 : 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: compact ? 86 : 110,
                    height: compact ? 86 : 110,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.primary, width: 2),
                    ),
                    child: Icon(
                      Icons.folder_open_rounded,
                      size: compact ? 42 : 54,
                      color: AppColors.primary,
                    ),
                  ),
                  SizedBox(height: compact ? 24 : 36),
                  Text(
                    isEn
                        ? 'Permission Needed to Find Your Music'
                        : 'برای دیدن آهنگات به مجوز نیاز دارم',
                    style: compact
                        ? AppTextStyles.titleLarge
                        : AppTextStyles.displayMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isEn
                        ? 'SpotyFa only reads audio files stored on your device. Everything stays private and offline.'
                        : 'این دسترسی فقط برای پیدا کردن و پخش آهنگ‌های داخل گوشی شما استفاده می‌شود و همه‌چیز کاملاً آفلاین باقی می‌ماند.',
                    style: AppTextStyles.bodyMedium.copyWith(height: 1.6),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: compact ? 28 : 44),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _requestPermission,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                color: Colors.black,
                                strokeWidth: 2,
                              ),
                            )
                          : Text(
                              isEn ? 'Grant Permission' : 'تایید مجوزها',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                    ),
                  ),
                  if (_permanentlyDenied) ...[
                    const SizedBox(height: 14),
                    TextButton.icon(
                      onPressed: () => openAppSettings(),
                      icon: const Icon(
                        Icons.settings_outlined,
                        color: AppColors.primary,
                        size: 18,
                      ),
                      label: Text(
                        isEn ? 'Open App Settings' : 'باز کردن تنظیمات گوشی',
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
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
