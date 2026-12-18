import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'main.dart'; // for navigatorKey
import 'presentation/providers/music_providers.dart';
import 'presentation/providers/player_providers.dart';
import 'presentation/screens/albums/albums_screen.dart';
import 'presentation/screens/home/home_screen.dart';
import 'presentation/screens/loading/loading_screen.dart';
import 'presentation/screens/onboarding/onboarding_screen.dart';
import 'presentation/screens/permission/permission_screen.dart';
import 'presentation/screens/player/now_playing_screen.dart';
import 'presentation/screens/settings/settings_screen.dart';
import 'presentation/screens/splash/splash_screen.dart';
import 'presentation/widgets/main_shell.dart';
import 'presentation/screens/search/search_screen.dart';

class SpotyFaApp extends ConsumerStatefulWidget {
  const SpotyFaApp({super.key});

  @override
  ConsumerState<SpotyFaApp> createState() => _SpotyFaAppState();
}

class _SpotyFaAppState extends ConsumerState<SpotyFaApp>
    with WidgetsBindingObserver {
  int _currentIndex = 0;
  Widget? _currentPage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _rescanMusic();
      // همگام‌سازی state پخش‌کننده با background
      ref.read(playerProvider.notifier).syncWithBackground();
    }
  }

  Future<void> _rescanMusic() async {
    try {
      await ref.read(rescanMusicProvider.future);
    } catch (e) {
      debugPrint('Error rescanning: $e');
    }
  }

  void _onNavTap(int index) {
    if (index == _currentIndex) return;

    setState(() {
      _currentIndex = index;
      switch (index) {
        case 0:
          _currentPage = const HomeScreen();
          break;
        case 1:
          _currentPage = const SearchScreen(); // TODO: SearchScreen
          break;
        case 2:
          _currentPage = const AlbumsScreen();
          break;
        case 3:
          _currentPage = const SettingsScreen();
          break;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SpotyFa',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.dark,
      locale: const Locale('fa', 'IR'),
      supportedLocales: const [
        Locale('fa', 'IR'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      navigatorKey: navigatorKey,
      home: const SplashScreen(),
      routes: {
        '/onboarding': (context) => const OnboardingScreen(),
        '/permission': (context) => const PermissionScreen(),
        '/loading': (context) => const LoadingScreen(),
        '/shell': (context) => MainShell(
              currentIndex: _currentIndex,
              onNavTap: _onNavTap,
              child: _currentPage ?? const HomeScreen(),
            ),
        '/now-playing': (context) => const NowPlayingScreen(),
      },
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(1.0),
          ),
          child: child!,
        );
      },
    );
  }
}
