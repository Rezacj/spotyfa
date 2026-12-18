import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/widgets/main_shell.dart';

class LoadingScreen extends ConsumerStatefulWidget {
  const LoadingScreen({super.key});

  @override
  ConsumerState<LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends ConsumerState<LoadingScreen> {
  int _scannedCount = 0;
  bool _isDone = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _startScanning();
  }

  Future<void> _startScanning() async {
    try {
      final repo = ref.read(musicRepositoryProvider);
      final songs = await repo.syncDeviceSongs(force: true);
      ref.invalidate(songsListProvider);
      ref.invalidate(artistsListProvider);

      if (mounted) {
        setState(() {
          _scannedCount = songs.length;
          _isDone = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _isDone = true;
        });
      }
    }

    await Future.delayed(const Duration(milliseconds: 900));

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => const MainShell(),
        transitionsBuilder: (_, a, __, c) =>
            FadeTransition(opacity: a, child: c),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEn = ref.watch(settingsProvider).localeCode == 'en';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 56,
                height: 56,
                child: CircularProgressIndicator(
                  value: _isDone ? 1.0 : null,
                  color: AppColors.primary,
                  strokeWidth: 3.5,
                ),
              ),
              const SizedBox(height: 36),
              Text(
                _hasError
                    ? (isEn ? 'Library Ready' : 'آماده‌سازی کتابخانه')
                    : (_isDone
                          ? (isEn ? 'Scan Complete' : 'جستجوی آهنگ‌ها کامل شد')
                          : (isEn
                                ? 'Scanning Your Music...'
                                : 'در حال پیدا کردن آهنگ‌های شما...')),
                style: AppTextStyles.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                _hasError
                    ? (isEn
                          ? 'You can rescan your music anytime from Settings.'
                          : 'هر زمان می‌توانید از بخش تنظیمات دوباره حافظه را اسکن کنید.')
                    : (_isDone
                          ? (isEn
                                ? '$_scannedCount songs found'
                                : '$_scannedCount آهنگ پیدا شد')
                          : (isEn
                                ? 'Please wait a moment...'
                                : 'لطفاً چند لحظه صبر کنید...')),
                style: AppTextStyles.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
