import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/constants/app_constants.dart';
import 'package:spotyfa/core/theme/app_theme.dart';
import 'package:spotyfa/data/datasources/local/shared_prefs_service.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/providers/transfer_providers.dart';
import 'package:spotyfa/presentation/screens/splash/splash_screen.dart';

class SpotyFaApp extends ConsumerStatefulWidget {
  const SpotyFaApp({super.key});

  @override
  ConsumerState<SpotyFaApp> createState() => _SpotyFaAppState();
}

class _SpotyFaAppState extends ConsumerState<SpotyFaApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      try {
        ref.read(sharedPrefsServiceProvider).flushPendingWrites();
        ref.read(playerNotifierProvider.notifier).flushPlaybackPosition();
        if (state == AppLifecycleState.detached &&
            ref.exists(localTransferServiceProvider)) {
          ref.read(localTransferServiceProvider).stopAll();
        }
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final locale = settings.localeCode == 'en'
        ? const Locale('en', 'US')
        : const Locale('fa', 'IR');

    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      locale: locale,
      supportedLocales: const [Locale('fa', 'IR'), Locale('en', 'US')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const SplashScreen(),
    );
  }
}
