import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/screens/permission/permission_screen.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final PageController _pageController = PageController();
  final TextEditingController _nameController = TextEditingController();
  int _currentPage = 0;

  static const String _logoSvg = '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M5 9.5C9.5 8 14.5 8.3 18.5 10.5" stroke="black" stroke-width="2.2" stroke-linecap="round"/>
  <path d="M6.5 13C10.2 11.8 14.2 12 17.3 13.8" stroke="black" stroke-width="1.9" stroke-linecap="round"/>
  <path d="M8 16.2C10.8 15.3 13.8 15.5 16 16.8" stroke="black" stroke-width="1.7" stroke-linecap="round"/>
</svg>
''';

  @override
  void dispose() {
    _pageController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _onNext() async {
    if (_currentPage < 2) {
      await _pageController.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
      );
      return;
    }

    final name = _nameController.text.trim();
    if (name.isNotEmpty) {
      await ref.read(settingsProvider.notifier).setUserName(name);
    }
    await ref.read(settingsProvider.notifier).setOnboardingCompleted(true);

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const PermissionScreen()),
    );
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (idx) => setState(() => _currentPage = idx),
                    children: [
                      _buildWelcomePage(isEn, compact),
                      _buildFeaturePage(isEn, compact),
                      _buildNamePage(isEn, compact),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: responsive.horizontalPadding + 4,
                    vertical: compact ? 14 : 20,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: List.generate(
                          3,
                          (idx) => AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            margin: const EdgeInsetsDirectional.only(end: 6),
                            width: _currentPage == idx ? 24 : 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: _currentPage == idx
                                  ? AppColors.primary
                                  : AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                      ElevatedButton(
                        onPressed: _onNext,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.black,
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 22 : 28,
                            vertical: compact ? 12 : 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(30),
                          ),
                        ),
                        child: Text(
                          _currentPage == 2
                              ? (isEn ? 'Get Started' : 'شروع')
                              : (isEn ? 'Continue' : 'ادامه'),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomePage(bool isEn, bool compact) {
    final badgeSize = compact ? 86.0 : 110.0;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 20 : 32,
          vertical: 16,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: badgeSize,
              height: badgeSize,
              padding: EdgeInsets.all(compact ? 18 : 24),
              decoration: BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.35),
                    blurRadius: 28,
                    spreadRadius: 4,
                  ),
                ],
              ),
              child: SvgPicture.string(_logoSvg),
            ),
            SizedBox(height: compact ? 24 : 36),
            Text(
              isEn ? 'Welcome to SpotyFa' : 'به اسپاتیفا خوش آمدید',
              style: compact
                  ? AppTextStyles.titleLarge
                  : AppTextStyles.displayMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            Text(
              isEn
                  ? 'Listen to all music saved on your phone cleanly and completely offline.'
                  : 'تمام آهنگ‌های ذخیره‌شده روی گوشی‌تان را با کیفیت بالا و بدون نیاز به اینترنت گوش دهید.',
              style: AppTextStyles.bodyMedium.copyWith(height: 1.6),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeaturePage(bool isEn, bool compact) {
    final badgeSize = compact ? 86.0 : 110.0;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 20 : 32,
          vertical: 16,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: badgeSize,
              height: badgeSize,
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.35),
                  width: 2,
                ),
              ),
              child: Icon(
                Icons.headphones_rounded,
                size: compact ? 42 : 54,
                color: AppColors.primary,
              ),
            ),
            SizedBox(height: compact ? 24 : 36),
            Text(
              isEn ? 'Your Music, Your Way' : 'لذت موسیقی، دقیقاً به سلیقه شما',
              style: compact
                  ? AppTextStyles.titleLarge
                  : AppTextStyles.displayMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            Text(
              isEn
                  ? 'Create custom playlists, boost bass or vocals with the equalizer, and control playback from anywhere.'
                  : 'پلی‌لیست‌های دلخواهتان را بسازید، با اکولایزر و تنظیم باس صدا را شخصی‌سازی کنید و همیشه موسیقی را همراه داشته باشید.',
              style: AppTextStyles.bodyMedium.copyWith(height: 1.6),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNamePage(bool isEn, bool compact) {
    final badgeSize = compact ? 82.0 : 100.0;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 20 : 32,
          vertical: 16,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: badgeSize,
              height: badgeSize,
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.35),
                  width: 2,
                ),
              ),
              child: Icon(
                Icons.person_outline_rounded,
                size: compact ? 40 : 48,
                color: AppColors.primary,
              ),
            ),
            SizedBox(height: compact ? 20 : 32),
            Text(
              isEn ? 'What is your name?' : 'اسمت رو بهم بگو',
              style: compact
                  ? AppTextStyles.titleLarge
                  : AppTextStyles.displayMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              isEn
                  ? 'Used to personalize your music library greeting'
                  : 'برای نمایش نام شما در صفحه اصلی کتابخانه',
              style: AppTextStyles.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _nameController,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 16),
              decoration: InputDecoration(
                hintText: isEn ? 'e.g., Alex...' : 'مثلاً: رضا یا سارا...',
                hintStyle: const TextStyle(color: AppColors.textMuted),
                filled: true,
                fillColor: AppColors.surfaceElevated,
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 16,
                  horizontal: 20,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
