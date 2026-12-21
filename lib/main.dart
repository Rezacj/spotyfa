import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/app.dart';
import 'package:spotyfa/core/platform/platform_capabilities.dart';
import 'package:spotyfa/data/datasources/local/audio_player_service.dart';
import 'package:spotyfa/data/datasources/local/isar_service.dart';
import 'package:spotyfa/data/datasources/local/shared_prefs_service.dart';
import 'package:spotyfa/presentation/providers/windows_library_providers.dart';

List<String> _extractStartupPaths(List<String> args) {
  if (!isWindowsDesktop) return const [];
  final paths = <String>[];
  for (final raw in args) {
    final value = raw.trim();
    if (value.isEmpty || value.startsWith('-')) continue;
    try {
      if (FileSystemEntity.typeSync(value) !=
          FileSystemEntityType.notFound) {
        paths.add(value);
      }
    } catch (_) {}
  }
  return paths;
}

Future<void> main(List<String> args) async {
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

    final startupPaths = _extractStartupPaths(args);

    runApp(
      ProviderScope(
        overrides: [
          isarServiceProvider.overrideWithValue(isarService),
          sharedPrefsServiceProvider.overrideWithValue(sharedPrefsService),
          audioPlayerServiceProvider.overrideWithValue(audioPlayerService),
          windowsStartupPathsProvider.overrideWithValue(startupPaths),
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
