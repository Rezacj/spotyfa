import 'dart:developer' as dev;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../data/datasources/local/audio_player_service.dart';
import '../../data/datasources/local/isar_service.dart';
import '../../data/models/song_model.dart';

// =============================================
// 📚 منبع پخش
// =============================================
enum PlaybackSource {
  allSongs, // همه آهنگ‌ها
  album, // آلبوم
  playlist, // پلی‌لیست
}

final playerProvider =
    StateNotifierProvider<PlayerNotifier, PlayerState>((ref) {
  final audioPlayerService = ref.watch(audioPlayerServiceProvider);
  final isarService = ref.watch(isarServiceProvider);
  return PlayerNotifier(audioPlayerService, isarService);
});

class PlayerNotifier extends StateNotifier<PlayerState> {
  final AudioPlayerService _audioPlayerService;
  final IsarService _isarService;

  PlayerNotifier(this._audioPlayerService, this._isarService)
      : super(const PlayerState.initial()) {
    _listenToPlayer();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settings = await _isarService.getSettings();
    if (settings != null) {
      state = state.copyWith(
        shuffleEnabled: settings.shuffleEnabled,
        repeatMode: settings.repeatMode,
      );
    }
  }

  Future<void> _saveSettings() async {
    final settings = await _isarService.getSettings();
    if (settings != null) {
      settings.shuffleEnabled = state.shuffleEnabled;
      settings.repeatMode = state.repeatMode;
      await _isarService.saveSettings(settings);
    }
  }

  // =============================================
  // 🔔 بررسی و درخواست مجوزهای لازم
  // =============================================
  Future<void> _ensurePermissions() async {
    // مجوز نوتیفیکیشن برای Android 13+ (API 33)
    final notificationStatus = await Permission.notification.status;
    if (notificationStatus.isDenied || notificationStatus.isRestricted) {
      final result = await Permission.notification.request();
      if (!result.isGranted) {
        dev.log(
            'Notification permission denied - media notification may not show');
      }
    }

    // مجوز صوتی برای Android 12-
    final audioStatus = await Permission.audio.status;
    if (audioStatus.isDenied || audioStatus.isRestricted) {
      final result = await Permission.audio.request();
      if (!result.isGranted) {
        dev.log('Audio permission denied - may not access media files');
      }
    }
  }

  void _listenToPlayer() {
    _audioPlayerService.positionStream.listen((position) {
      state = state.copyWith(position: position);
    });

    _audioPlayerService.durationStream.listen((duration) {
      state = state.copyWith(duration: duration ?? Duration.zero);
    });

    _audioPlayerService.playingStream.listen((isPlaying) {
      state = state.copyWith(isPlaying: isPlaying);
    });

    _audioPlayerService.currentIndexStream.listen((index) {
      dev.log(
          '🎵 currentIndexStream fired: index=$index, queueLen=${state.currentQueue.length}, currentIndex=${state.currentIndex}');
      if (index != null && index >= 0 && index < state.currentQueue.length) {
        final newSong = state.currentQueue[index];
        dev.log('🎵 Updating state: newSong=${newSong.title}, newIndex=$index');
        state = state.copyWith(
          currentSong: newSong,
          currentIndex: index,
        );
        // بروزرسانی کاور و متادیتای نوتیفیکیشن
        _audioPlayerService.setCurrentMediaItem(newSong);
        // Track play count for the new song
        _trackSongPlay(newSong);
        // Save last session state
        _saveLastSession(newSong);
      } else {
        dev.log(
            '🎵 ⚠️ Index out of bounds or null: index=$index, queueLen=${state.currentQueue.length}');
      }
    });

    _audioPlayerService.shuffleModeStream.listen((enabled) {
      state = state.copyWith(shuffleEnabled: enabled);
    });

    _audioPlayerService.loopModeStream.listen((mode) {
      final repeatMode = switch (mode) {
        LoopMode.off => 0,
        LoopMode.all => 1,
        LoopMode.one => 2,
      };
      state = state.copyWith(repeatMode: repeatMode);
    });
  }

  // =============================================
  // 🎵 پخش همه آهنگ‌ها
  // =============================================
  Future<void> playAllSongs(List<SongModel> songs, int initialIndex) async {
    await _playQueue(
      songs: songs,
      initialIndex: initialIndex,
      source: PlaybackSource.allSongs,
      sourceId: null,
    );
  }

  // =============================================
  // 💿 پخش آلبوم
  // =============================================
  Future<void> playAlbum(
    List<SongModel> songs,
    int initialIndex,
    int albumId,
  ) async {
    await _playQueue(
      songs: songs,
      initialIndex: initialIndex,
      source: PlaybackSource.album,
      sourceId: albumId,
    );
  }

  // =============================================
  // 📝 پخش پلی‌لیست
  // =============================================
  Future<void> playPlaylist(
    List<SongModel> songs,
    int initialIndex,
    int playlistId,
  ) async {
    await _playQueue(
      songs: songs,
      initialIndex: initialIndex,
      source: PlaybackSource.playlist,
      sourceId: playlistId,
    );
  }

  // =============================================
  // 🎵 پخش صف - متد داخلی
  // =============================================
  Future<void> _playQueue({
    required List<SongModel> songs,
    required int initialIndex,
    required PlaybackSource source,
    required int? sourceId,
  }) async {
    // اطمینان از مجوزهای لازم
    await _ensurePermissions();

    // Set queue in state FIRST so currentIndexStream listener can find the song
    state = state.copyWith(
      currentQueue: songs,
      currentSong: songs[initialIndex],
      currentIndex: initialIndex,
      source: source,
      sourceId: sourceId,
      isPlaying: true,
    );

    final filePaths = songs.map((s) => s.filePath).toList();

    await _audioPlayerService.playPlaylist(
      filePaths,
      initialIndex,
      songs: songs,
    );

    // Track play count for the current song
    _trackSongPlay(songs[initialIndex]);
  }

  // =============================================
  // 📊 ثبت پخش آهنگ (playCount + lastPlayed)
  // =============================================
  Future<void> _trackSongPlay(SongModel song) async {
    try {
      final songToUpdate = await _isarService.getSongById(song.id);
      if (songToUpdate != null) {
        songToUpdate.playCount += 1;
        songToUpdate.lastPlayed = DateTime.now();
        await _isarService.saveSong(songToUpdate);
      }
    } catch (e) {
      dev.log('Error tracking song play: $e');
    }
  }

  // =============================================
  // 🔄 بازیابی جلسه قبلی (برای continueLastPlayback - cold start)
  // =============================================
  Future<void> restoreLastSession() async {
    final settings = await _isarService.getSettings();
    if (settings == null ||
        !settings.continueLastPlayback ||
        settings.lastPlayedSongId == null) {
      return;
    }

    final lastSong = await _isarService.getSongById(settings.lastPlayedSongId!);
    if (lastSong == null) return;

    // Get the source queue based on source type
    List<SongModel> queue = [];
    int index = 0;

    switch (settings.lastPlaybackSource) {
      case 0: // allSongs
        queue = await _isarService.getAllSongs();
        index = queue.indexWhere((s) => s.id == lastSong.id);
        break;
      case 1: // album
        if (settings.lastPlaybackSourceId != null) {
          queue =
              await _isarService.getAlbumSongs(settings.lastPlaybackSourceId!);
          index = queue.indexWhere((s) => s.id == lastSong.id);
        }
        break;
      case 2: // playlist
        if (settings.lastPlaybackSourceId != null) {
          queue = await _isarService
              .getPlaylistSongs(settings.lastPlaybackSourceId!);
          index = queue.indexWhere((s) => s.id == lastSong.id);
        }
        break;
    }

    if (queue.isNotEmpty && index >= 0) {
      final lastPlaybackSource = settings.lastPlaybackSource ?? 0;
      await _playQueue(
        songs: queue,
        initialIndex: index,
        source: PlaybackSource.values[lastPlaybackSource],
        sourceId: settings.lastPlaybackSourceId,
      );

      // Restore position
      if (settings.lastPlaybackPosition != null &&
          settings.lastPlaybackPosition! > 0) {
        await _audioPlayerService.seekTo(
          Duration(milliseconds: settings.lastPlaybackPosition!),
        );
      }

      // If was playing, resume
      if (settings.wasPlaying) {
        await _audioPlayerService.resume();
      }
    }
  }

  // =============================================
  // 🔄 همگام‌سازی با پخش‌کننده Background (برای resume از background)
  // =============================================
  Future<void> syncWithBackground() async {
    dev.log('🔄 syncWithBackground called');

    // بررسی اینکه آیا در audio_service چیزی در حال پخش است
    final currentIdx = _audioPlayerService.currentIndex;
    final isPlaying = _audioPlayerService.isPlaying;
    final queueLen = _audioPlayerService.sequenceLength;

    dev.log(
        '🔄 Background state: currentIndex=$currentIdx, isPlaying=$isPlaying, queueLen=$queueLen');

    // اگر در background چیزی پخش می‌شود، همگام‌سازی کن
    if (currentIdx != null && currentIdx >= 0 && queueLen > 0) {
      bool needsSync = false;

      // چک 1: state خالی است
      if (state.currentQueue.isEmpty) {
        dev.log('🔄 State queue is empty');
        needsSync = true;
      }
      // چک 2: currentIndex تغییر کرده
      else if (state.currentIndex != currentIdx) {
        dev.log(
            '🔄 currentIndex changed: ${state.currentIndex} -> $currentIdx');
        needsSync = true;
      }
      // چک 3: صف stale است (instance‌ها از دیتابیس reload شده‌اند، IDها فرق دارند)
      else if (state.currentQueue.length == queueLen &&
          currentIdx < state.currentQueue.length) {
        final bgSongId = state.currentQueue[currentIdx].id;
        // اگر آهنگ در حال پخش در صف state با آهنگ در دیتابیس متفاوت است (ID فرق دارد)، stale است
        // چون rescanMusicProvider باعث می‌شود instance‌های جدید با IDهای جدید ساخته شوند
        final settings = await _isarService.getSettings();
        if (settings != null &&
            settings.lastPlaybackSource != null &&
            settings.lastPlaybackSourceId != null) {
          List<SongModel> freshQueue = [];
          switch (settings.lastPlaybackSource!) {
            case 0:
              freshQueue = await _isarService.getAllSongs();
              break;
            case 1:
              freshQueue = await _isarService
                  .getAlbumSongs(settings.lastPlaybackSourceId!);
              break;
            case 2:
              freshQueue = await _isarService
                  .getPlaylistSongs(settings.lastPlaybackSourceId!);
              break;
          }
          if (freshQueue.length == queueLen && currentIdx < freshQueue.length) {
            final freshSongId = freshQueue[currentIdx].id;
            if (bgSongId != freshSongId) {
              dev.log(
                  '🔄 Queue is stale: oldId=$bgSongId, freshId=$freshSongId');
              needsSync = true;
            }
          }
        }
      }

      if (needsSync) {
        dev.log('🔄 Restoring queue from database...');

        // باید صف را از دیتابیس بازسازی کنیم بر اساس منبع ذخیره شده
        final settings = await _isarService.getSettings();
        if (settings != null &&
            settings.lastPlaybackSource != null &&
            settings.lastPlaybackSourceId != null) {
          List<SongModel> queue = [];
          int index = currentIdx;

          switch (settings.lastPlaybackSource!) {
            case 0: // allSongs
              queue = await _isarService.getAllSongs();
              break;
            case 1: // album
              queue = await _isarService
                  .getAlbumSongs(settings.lastPlaybackSourceId!);
              break;
            case 2: // playlist
              queue = await _isarService
                  .getPlaylistSongs(settings.lastPlaybackSourceId!);
              break;
          }

          if (queue.isNotEmpty && index < queue.length) {
            // State را آپدیت کنیم بدون اینکه دوباره پخش شروع کنیم
            state = state.copyWith(
              currentQueue: queue,
              currentIndex: index,
              currentSong: queue[index],
              source: PlaybackSource.values[settings.lastPlaybackSource!],
              sourceId: settings.lastPlaybackSourceId,
              isPlaying: isPlaying,
              position: _audioPlayerService.position,
              duration: _audioPlayerService.duration ?? Duration.zero,
            );

            // متادیتای نوتیفیکیشن را هم آپدیت کنیم
            _audioPlayerService.setCurrentMediaItem(queue[index]);
            dev.log(
                '🔄 Synced Riverpod state with background: song="${queue[index].title}" (id=${queue[index].id})');
          }
        }
      } else {
        dev.log('🔄 State already in sync');
      }
    }

    // اگر restoreLastSession فعال است اما sync بالا کار نکرد (cold start)، آن را امتحان کن
    if (state.currentQueue.isEmpty) {
      await restoreLastSession();
    }
  }

  // =============================================
  // 💾 ذخیره جلسه فعلی برای بازیابی بعدی
  // =============================================
  Future<void> _saveLastSession(SongModel song) async {
    final settings = await _isarService.getSettings();
    if (settings == null) return;

    settings.lastPlayedSongId = song.id;
    settings.lastPlaybackSource = PlaybackSource.values.indexOf(state.source);
    settings.lastPlaybackSourceId = state.sourceId;
    settings.lastPlaybackPosition = state.position.inMilliseconds;
    settings.wasPlaying = state.isPlaying;

    await _isarService.saveSettings(settings);
  }

  // =============================================
  // ⏯️ پخش/توقف
  // =============================================
  Future<void> togglePlayPause() async {
    if (state.isPlaying) {
      await _audioPlayerService.pause();
    } else {
      await _audioPlayerService.resume();
    }
  }

  // =============================================
  // ⏩ Seek
  // =============================================
  Future<void> seekTo(Duration position) async {
    await _audioPlayerService.seekTo(position);
  }

  // =============================================
  // ⏭️ بعدی - فقط در صف فعلی
  // =============================================
  Future<void> next() async {
    await _audioPlayerService.next();
  }

  // =============================================
  // ⏮️ قبلی - فقط در صف فعلی
  // =============================================
  Future<void> previous() async {
    await _audioPlayerService.previous();
  }

  // =============================================
  // 🔀 Shuffle - فقط صف فعلی
  // =============================================
  Future<void> toggleShuffle() async {
    final newShuffleValue = !state.shuffleEnabled;

    if (newShuffleValue) {
      await _audioPlayerService.setRepeat(LoopMode.off);
    }

    await _audioPlayerService.setShuffle(newShuffleValue);
    await _saveSettings();
  }

  // =============================================
  // 🔀 تنظیم مستقیم Shuffle - از تنظیمات
  // =============================================
  Future<void> setShuffleEnabled(bool enabled) async {
    if (enabled) {
      await _audioPlayerService.setRepeat(LoopMode.off);
    }

    await _audioPlayerService.setShuffle(enabled);
    await _saveSettings();
  }

  // =============================================
  // 🔁 Repeat
  // =============================================
  Future<void> toggleRepeat() async {
    final nextMode = switch (state.repeatMode) {
      0 => LoopMode.all,
      1 => LoopMode.one,
      2 => LoopMode.off,
      _ => LoopMode.off,
    };

    if (nextMode != LoopMode.off) {
      await _audioPlayerService.setShuffle(false);
    }

    await _audioPlayerService.setRepeat(nextMode);
    await _saveSettings();
  }

  // =============================================
  // 🔁 تنظیم مستقیم Repeat - از تنظیمات
  // =============================================
  Future<void> setRepeatMode(int mode) async {
    final loopMode = switch (mode) {
      0 => LoopMode.off,
      1 => LoopMode.all,
      2 => LoopMode.one,
      _ => LoopMode.off,
    };

    if (loopMode != LoopMode.off) {
      await _audioPlayerService.setShuffle(false);
    }

    await _audioPlayerService.setRepeat(loopMode);
    await _saveSettings();
  }

  // =============================================
  // ⏹️ توقف کامل
  // =============================================
  Future<void> stopAndClear() async {
    await _audioPlayerService.stopAndClearService();
    state = PlayerState.initial();
  }
}

class PlayerState {
  final SongModel? currentSong;
  final List<SongModel> currentQueue;
  final int currentIndex;
  final PlaybackSource source;
  final int? sourceId;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final bool shuffleEnabled;
  final int repeatMode;

  const PlayerState({
    this.currentSong,
    this.currentQueue = const [],
    this.currentIndex = 0,
    this.source = PlaybackSource.allSongs,
    this.sourceId,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.shuffleEnabled = false,
    this.repeatMode = 0,
  });

  const PlayerState.initial()
      : currentSong = null,
        currentQueue = const [],
        currentIndex = 0,
        source = PlaybackSource.allSongs,
        sourceId = null,
        isPlaying = false,
        position = Duration.zero,
        duration = Duration.zero,
        shuffleEnabled = false,
        repeatMode = 0;

  PlayerState copyWith({
    SongModel? currentSong,
    List<SongModel>? currentQueue,
    int? currentIndex,
    PlaybackSource? source,
    int? sourceId,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    bool? shuffleEnabled,
    int? repeatMode,
  }) {
    return PlayerState(
      currentSong: currentSong ?? this.currentSong,
      currentQueue: currentQueue ?? this.currentQueue,
      currentIndex: currentIndex ?? this.currentIndex,
      source: source ?? this.source,
      sourceId: sourceId ?? this.sourceId,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      repeatMode: repeatMode ?? this.repeatMode,
    );
  }
}
