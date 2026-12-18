import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/app.dart';
import 'package:spotyfa/data/datasources/local/audio_player_service.dart';
import 'package:spotyfa/data/datasources/local/isar_service.dart';
import 'package:spotyfa/data/datasources/local/shared_prefs_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  debugPrint('STARTUP: 1 - Flutter binding initialized');

  try {
    debugPrint('STARTUP: 2 - Isar initialization started');
    final isarService = IsarService();
    await isarService.init();
    debugPrint('STARTUP: 3 - Isar initialization completed');

    debugPrint('STARTUP: 4 - SharedPreferences initialization started');
    final sharedPrefsService = SharedPrefsService();
    await sharedPrefsService.init();
    debugPrint('STARTUP: 5 - SharedPreferences initialization completed');

    debugPrint('STARTUP: 6 - Loading initial settings');
    final initialSettings = sharedPrefsService.getSettings();
    debugPrint('STARTUP: 7 - Initial settings loaded');

    debugPrint('STARTUP: 8 - AudioPlayerService initialization started');
    final audioPlayerService = AudioPlayerService();
    await audioPlayerService.init(initialSettings: initialSettings);
    debugPrint('STARTUP: 9 - AudioPlayerService initialization completed');

    debugPrint('STARTUP: 10 - Calling runApp');

    runApp(
      ProviderScope(
        overrides: [
          isarServiceProvider.overrideWithValue(isarService),
          sharedPrefsServiceProvider.overrideWithValue(sharedPrefsService),
          audioPlayerServiceProvider.overrideWithValue(audioPlayerService),
        ],
        child: const SpotyFaApp(),
      ),
    );

    debugPrint('STARTUP: 11 - runApp completed');
  } catch (e, stackTrace) {
    debugPrint('STARTUP ERROR: $e');
    debugPrint('STARTUP STACKTRACE: $stackTrace');
    rethrow;
  }
}
