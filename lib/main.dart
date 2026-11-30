import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar/isar.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/constants/app_constants.dart';
import 'data/datasources/local/audio_service.dart';
import 'data/models/album_model.dart';
import 'data/models/artist_model.dart';
import 'data/models/playlist_model.dart';
import 'data/models/settings_model.dart';
import 'data/models/song_model.dart';

/// Method channel for handling notification click
const MethodChannel _notificationChannel = MethodChannel('com.spotyfa.music/notification');

/// Global navigator key for notification navigation
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

/// Shared AudioPlayer instance for the audio service
final AudioPlayer sharedAudioPlayer = AudioPlayer();

/// Global audio handler reference (set after AudioService.init)
SpotyFaAudioHandler? _globalAudioHandler;

SpotyFaAudioHandler? get globalAudioHandler => _globalAudioHandler;

void _setGlobalAudioHandler(SpotyFaAudioHandler handler) {
  _globalAudioHandler = handler;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppConstants.secondaryColor,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // Initialize Isar
  final dir = await getApplicationDocumentsDirectory();
  final isar = await Isar.open(
    [
      SongModelSchema,
      PlaylistModelSchema,
      AlbumModelSchema,
      ArtistModelSchema,
      SettingsModelSchema,
    ],
    directory: dir.path,
    name: AppConstants.databaseName,
  );

  // Setup notification click handler for Android
  if (Platform.isAndroid) {
    _setupNotificationHandler();
  }

  runApp(
    ProviderScope(
      overrides: [
        isarProvider.overrideWithValue(isar),
      ],
      child: const SpotyFaApp(),
    ),
  );
  
  // Initialize AudioService AFTER runApp so Flutter engine and plugins are ready
  // Use addPostFrameCallback to run after the first frame is rendered
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _initAudioService();
  });
}

/// Initialize audio service with proper config for media notification
Future<void> _initAudioService() async {
  debugPrint('>>> Starting AudioService.init()...');
  try {
    final handler = await AudioService.init(
      builder: () {
        debugPrint('>>> AudioService builder called, creating SpotyFaAudioHandler');
        return SpotyFaAudioHandler(
          sharedAudioPlayer,
          // The background handler will call the globally set callbacks
          onNext: () async => _globalOnNext?.call(),
          onPrevious: () async => _globalOnPrevious?.call(),
        );
      },
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.spotyfa.music.audio',
        androidNotificationChannelName: 'SpotyFa Music Playback',
        androidNotificationChannelDescription: 'Music playback controls and progress',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        androidShowNotificationBadge: true,
        androidResumeOnClick: true,
        notificationColor: Color(0xFF1DB954),
      ),
    );
    debugPrint('>>> AudioService.init() returned handler: $handler');
    _setGlobalAudioHandler(handler as SpotyFaAudioHandler);
    debugPrint('>>> AudioService initialized successfully at startup, global handler set');
  } catch (e, stackTrace) {
    debugPrint('>>> AudioService init ERROR: $e');
    debugPrint('>>> Stack trace: $stackTrace');
    // RE-THROW to crash and see the real error instead of silent failure
    rethrow;
  }
}

/// Global callbacks for media button handling (set by AudioPlayerService)
/// These are called by the background handler created in _initAudioService
Future<void> Function()? _globalOnNext;
Future<void> Function()? _globalOnPrevious;

void setGlobalMediaCallbacks({
  Future<void> Function()? onNext,
  Future<void> Function()? onPrevious,
}) {
  _globalOnNext = onNext;
  _globalOnPrevious = onPrevious;
}

/// Setup notification click handler for Android
void _setupNotificationHandler() {
  _notificationChannel.setMethodCallHandler((call) async {
    if (call.method == 'onNotificationClick') {
      // Navigate to NowPlaying screen
      _navigateToNowPlaying();
    }
  });
}

/// Navigate to NowPlaying screen from notification
void _navigateToNowPlaying() {
  final navigator = navigatorKey.currentState;
  if (navigator != null) {
    // Check if already on NowPlaying screen
    final currentRoute = navigator.context.widget.toString();
    if (!currentRoute.contains('NowPlayingScreen')) {
      navigator.pushNamed('/now-playing');
    }
  }
}

// Isar Provider
final isarProvider = Provider<Isar>((ref) {
  throw UnimplementedError('Isar instance must be provided in main');
});