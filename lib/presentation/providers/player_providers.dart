
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../data/datasources/local/audio_player_service.dart';
import '../../data/datasources/local/isar_service.dart';
import '../../data/models/song_model.dart';

// =============================================
// 📚 منبع پخش
// =============================================
enum PlaybackSource {
  allSongs, // همه آهنگ‌ها
  album, // آلبوم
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
      if (index != null &&
          index >= 0 &&
          index < state.currentQueue.length) {
        state = state.copyWith(
          currentSong: state.currentQueue[index],
          currentIndex: index,
        );
        // بروزرسانی کاور و متادیتای نوتیفیکیشن
        _audioPlayerService.setCurrentMediaItem(state.currentQueue[index]);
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
  // 🎵 پخش صف - متد داخلی
  // =============================================
  Future<void> _playQueue({
    required List<SongModel> songs,
    required int initialIndex,
    required PlaybackSource source,
    required int? sourceId,
  }) async {
    final filePaths = songs.map((s) => s.filePath).toList();

    await _audioPlayerService.playPlaylist(
      filePaths,
      initialIndex,
      songs: songs,
    );

    state = state.copyWith(
      currentQueue: songs,
      currentSong: songs[initialIndex],
      currentIndex: initialIndex,
      source: source,
      sourceId: sourceId,
      isPlaying: true,
    );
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
    await _audioPlayerService.stop();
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