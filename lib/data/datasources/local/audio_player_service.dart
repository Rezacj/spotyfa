import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import '../../models/song_model.dart';
import 'audio_query_service.dart';
import 'audio_service.dart';

// Import global callbacks from main.dart
import 'package:spotyfa/main.dart' as app_main;

final audioPlayerServiceProvider = Provider<AudioPlayerService>((ref) {
  final audioQueryService = ref.watch(audioQueryServiceProvider);
  return AudioPlayerService(audioQueryService);
});

class AudioPlayerService {
  final AudioQueryService _audioQueryService;
  SpotyFaAudioHandler? _audioHandler;
  bool _handlerInitializing = false;

  AudioPlayerService(this._audioQueryService);

  AudioPlayer get _player => app_main.sharedAudioPlayer;

  SpotyFaAudioHandler? get _globalHandler => app_main.globalAudioHandler;

  // =============================================
  // 🎧 Get handler for metadata updates (service initialized in main.dart)
  // =============================================
  Future<SpotyFaAudioHandler?> _ensureHandler() async {
    // Return existing handler if already connected
    if (_audioHandler != null) return _audioHandler;
    
    // If already initializing, wait for it to complete
    if (_handlerInitializing) {
      for (int i = 0; i < 50; i++) {
        await Future.delayed(const Duration(milliseconds: 100));
        if (_audioHandler != null) return _audioHandler;
        if (!_handlerInitializing) break;
      }
      return _audioHandler;
    }
    
    _handlerInitializing = true;
    try {
      // The service is already running from main.dart init.
      // Use the globally stored handler reference.
      _audioHandler = _globalHandler;
      if (_audioHandler != null) {
        debugPrint('Using global audio handler from main.dart');
      } else {
        debugPrint('Global audio handler not available');
      }
    } catch (e) {
      debugPrint('Error getting audio handler: $e');
      // Fallback: create a local handler for metadata (won't have foreground service)
      try {
        _audioHandler = SpotyFaAudioHandler(
          _player,
          onNext: next,
          onPrevious: previous,
        );
        debugPrint('Created fallback handler (no foreground service)');
      } catch (e2) {
        debugPrint('Failed to create fallback handler: $e2');
        _audioHandler = null;
      }
    } finally {
      _handlerInitializing = false;
    }
    
    // Update global callbacks so background handler can call them
    app_main.setGlobalMediaCallbacks(
      onNext: next,
      onPrevious: previous,
    );
    
    return _audioHandler;
  }

  // =============================================
  // 🎵 متادیتای صف - برای نوتیفیکیشن
  // =============================================
  Future<void> setQueueMetadata(List<SongModel> songs, int index) async {
    final handler = await _ensureHandler();
    if (handler == null) return;

    try {
      final items = <MediaItem>[];
      
      for (final song in songs) {
        final artUri = await _resolveArtUri(song);
        items.add(
          MediaItem(
            id: song.filePath,
            title: song.title,
            artist: song.artist,
            album: song.album,
            duration: Duration(milliseconds: song.duration),
            artUri: artUri,
          ),
        );
      }

      handler.queue.add(items);
      if (index >= 0 && index < items.length) {
        handler.mediaItem.add(items[index]);
      }
    } catch (e) {
      debugPrint('Error setting queue metadata: $e');
    }
  }

  // =============================================
  // 🖼️ آهنگ فعلی + کاور - برای نوتیفیکیشن
  // =============================================
  Future<void> setCurrentMediaItem(SongModel song) async {
    final handler = await _ensureHandler();
    if (handler == null) return;

    try {
      handler.mediaItem.add(
        MediaItem(
          id: song.filePath,
          title: song.title,
          artist: song.artist,
          album: song.album,
          duration: Duration(milliseconds: song.duration),
          artUri: await _resolveArtUri(song),
        ),
      );
    } catch (e) {
      debugPrint('Error setting media item: $e');
    }
  }

  // =============================================
  // 🖼️ تبدیل کاور به Uri فایل - کش روی دیسک
  // =============================================
  Future<Uri?> _resolveArtUri(SongModel song) async {
    if (song.albumArtPath != null && song.albumArtPath!.isNotEmpty) {
      final file = File(song.albumArtPath!);
      if (file.existsSync()) return file.uri;
    }

    if (song.albumId == null) return null;

    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/artwork_${song.albumId}.jpg');

      if (!file.existsSync()) {
        final bytes = await _audioQueryService.getAlbumArtwork(song.albumId!);
        if (bytes == null || bytes.isEmpty) return null;
        await file.writeAsBytes(bytes);
      }

      return file.uri;
    } catch (e) {
      debugPrint('Error resolving artwork uri: $e');
      return null;
    }
  }


  // پخش یک آهنگ
  Future<void> playSong(String filePath) async {
    try {
      await _player.setFilePath(filePath);
      final handler = await _ensureHandler();
      debugPrint('Audio handler initialized: ${handler != null}');
      debugPrint('Player state before play: playing=${_player.playing}, processingState=${_player.processingState}');
      // Use handler.play() to start foreground service properly
      await handler?.play();
      debugPrint('Player state after play: playing=${_player.playing}, processingState=${_player.processingState}');
    } catch (e) {
      debugPrint('Error playing song: $e');
    }
  }

  // پخش لیست آهنگ‌ها
  Future<void> playPlaylist(
    List<String> filePaths,
    int initialIndex, {
    List<SongModel>? songs,
  }) async {
    try {
      final playlist = ConcatenatingAudioSource(
        children: filePaths.map((path) => AudioSource.file(path)).toList(),
      );

      await _player.setAudioSource(playlist, initialIndex: initialIndex);

      // متادیتای نوتیفیکیشن - باید قبل از play() تنظیم بشه
      if (songs != null) {
        await setQueueMetadata(songs, initialIndex);
      } else {
        await _ensureHandler();
      }

      // استفاده از handler.play() برای استارت درست foreground service
      final handler = await _ensureHandler();
      debugPrint('Audio handler initialized: ${handler != null}');
      debugPrint('Player state before play: playing=${_player.playing}, processingState=${_player.processingState}');
      await handler?.play();
      debugPrint('Player state after play: playing=${_player.playing}, processingState=${_player.processingState}');
    } catch (e) {
      debugPrint('Error playing playlist: $e');
    }
  }

  // توقف
  Future<void> pause() async {
    final handler = await _ensureHandler();
    await handler?.pause();
  }

  // ادامه
  Future<void> resume() async {
    final handler = await _ensureHandler();
    await handler?.play();
  }

  // توقف کامل
  Future<void> stop() async {
    final handler = await _ensureHandler();
    await handler?.stop();
  }

  // Seek
  Future<void> seekTo(Duration position) async {
    try {
      await _player.seek(position);
    } catch (e) {
      debugPrint('Error seek: $e');
    }
  }

  // =============================================
  // ⏭️ آهنگ بعدی
  // =============================================
  Future<void> next() async {
    try {
      if (_player.shuffleModeEnabled) {
        await _player.seekToNext();
      } else {
        final currentIndex = _player.currentIndex ?? 0;
        final totalSongs = _player.sequence.length;

        if (totalSongs == 0) return;

        final nextIndex = (currentIndex + 1) % totalSongs;

        await _player.seek(
          Duration.zero,
          index: nextIndex,
        );
      }
      final handler = await _ensureHandler();
      await handler?.play();
    } catch (e) {
      debugPrint('Error next: $e');
    }
  }

  // =============================================
  // ⏮️ آهنگ قبلی
  // =============================================
  Future<void> previous() async {
    try {
      // اگه بیشتر از ۵ ثانیه از آهنگ گذشته، برگرد به اول همون آهنگ
      if (_player.position > const Duration(seconds: 5)) {
        await _player.seek(Duration.zero);
        final handler = await _ensureHandler();
        await handler?.play();
        return;
      }

      // اگه کمتر از ۵ ثانیه گذشته، برو به آهنگ قبلی
      if (_player.shuffleModeEnabled) {
        await _player.seekToPrevious();
      } else {
        final currentIndex = _player.currentIndex ?? 0;
        final totalSongs = _player.sequence.length;

        if (totalSongs == 0) return;

        final previousIndex = (currentIndex - 1 + totalSongs) % totalSongs;

        await _player.seek(
          Duration.zero,
          index: previousIndex,
        );
      }
      final handler = await _ensureHandler();
      await handler?.play();
    } catch (e) {
      debugPrint('Error previous: $e');
    }
  }

  // Update current media item in audio_service after track change
  Future<void> updateCurrentMediaItem(SongModel song) async {
    try {
      final handler = await _ensureHandler();
      if (handler == null) return;

      handler.mediaItem.add(
        MediaItem(
          id: song.filePath,
          title: song.title,
          artist: song.artist,
          album: song.album,
          duration: Duration(milliseconds: song.duration),
          artUri: await _resolveArtUri(song),
        ),
      );
    } catch (e) {
      debugPrint('Error updating media item: $e');
    }
  }

  // Shuffle
  Future<void> setShuffle(bool enabled) async {
    try {
      await _player.setShuffleModeEnabled(enabled);
      debugPrint('Shuffle set to: $enabled');
    } catch (e) {
      debugPrint('Error shuffle: $e');
    }
  }

  // Repeat
  Future<void> setRepeat(LoopMode mode) async {
    try {
      await _player.setLoopMode(mode);
      debugPrint('Repeat set to: $mode');
    } catch (e) {
      debugPrint('Error repeat: $e');
    }
  }

  // Stream ها
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<bool> get playingStream => _player.playingStream;
  Stream<int?> get currentIndexStream => _player.currentIndexStream;
  Stream<bool> get shuffleModeStream => _player.shuffleModeEnabledStream;
  Stream<LoopMode> get loopModeStream => _player.loopModeStream;

  // وضعیت فعلی
  bool get isPlaying => _player.playing;
  Duration get position => _player.position;
  Duration? get duration => _player.duration;
  int? get currentIndex => _player.currentIndex;
  int get sequenceLength => _player.sequence.length;
  bool get isShuffleEnabled => _player.shuffleModeEnabled;
  LoopMode get loopMode => _player.loopMode;

  // بستن
  Future<void> dispose() async {
    await _player.dispose();
  }

  // Stop and clear audio service (for mini player dismiss)
  Future<void> stopAndClearService() async {
    try {
      final handler = await _ensureHandler();
      await handler?.stop();
      if (_audioHandler != null) {
        _audioHandler = null;
        _handlerInitializing = false;
      }
    } catch (e) {
      debugPrint('Error stopping audio service: $e');
    }
  }
}
