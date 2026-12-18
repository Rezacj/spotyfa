import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/screens/onboarding/onboarding_screen.dart';
import 'package:spotyfa/presentation/screens/permission/permission_screen.dart';
import 'package:spotyfa/presentation/widgets/main_shell.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<double> _scaleAnimation;
  Timer? _navigationTimer;

  static const String _logoSvg = '''
<svg viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
  <path d="M5 9.5C9.5 8 14.5 8.3 18.5 10.5" stroke="black" stroke-width="2.2" stroke-linecap="round"/>
  <path d="M6.5 13C10.2 11.8 14.2 12 17.3 13.8" stroke="black" stroke-width="1.9" stroke-linecap="round"/>
  <path d="M8 16.2C10.8 15.3 13.8 15.5 16 16.8" stroke="black" stroke-width="1.7" stroke-linecap="round"/>
</svg>
''';

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _fadeAnimation = CurvedAnimation(parent: _controller, curve: Curves.easeIn);

    _scaleAnimation = Tween<double>(
      begin: 0.85,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));

    _controller.forward();
    _navigationTimer = Timer(
      const Duration(milliseconds: 1500),
      _navigateToNext,
    );
  }

  void _navigateToNext() {
    if (!mounted) return;

    final settings = ref.read(settingsProvider);

    final Widget nextScreen;
    if (!settings.onboardingCompleted) {
      nextScreen = const OnboardingScreen();
    } else if (!settings.permissionGranted) {
      nextScreen = const PermissionScreen();
    } else {
      nextScreen = const MainShell();
    }

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => nextScreen,
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(opacity: animation, child: child);
        },
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEn = ref.watch(settingsProvider).localeCode == 'en';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: FadeTransition(
          opacity: _fadeAnimation,
          child: ScaleTransition(
            scale: _scaleAnimation,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 96,
                  height: 96,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.35),
                        blurRadius: 36,
                        spreadRadius: 6,
                      ),
                    ],
                  ),
                  child: SvgPicture.string(_logoSvg),
                ),
                const SizedBox(height: 24),
                const Text('SpotyFa', style: AppTextStyles.displayLarge),
                const SizedBox(height: 6),
                Text(
                  isEn ? 'Offline Music Player' : 'موزیک پلیر آفلاین',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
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
