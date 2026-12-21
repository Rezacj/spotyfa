import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:spotyfa/data/datasources/local/audio_player_service.dart';
import 'package:spotyfa/data/datasources/local/shared_prefs_service.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';

/// Diagnostic helper for track selection race tracing
void _logTrackSelection(String message, {DateTime? start}) {
  final now = DateTime.now();
  final ts = now.millisecondsSinceEpoch % 1000000;
  final elapsed = start != null ? now.difference(start).inMilliseconds : 0;
  debugPrint('TRACK_SELECTION_TRACE: $message [ts=${ts}ms elapsed=${elapsed}ms]');
}

class CurrentPlayerState {
  final SongModel? currentSong;
  final List<SongModel> playlist;
  final int currentIndex;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final bool isShuffle;
  final LoopMode loopMode;
  final Duration? sleepRemaining;
  final String? errorMessage;

  const CurrentPlayerState({
    this.currentSong,
    this.playlist = const [],
    this.currentIndex = 0,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.isShuffle = false,
    this.loopMode = LoopMode.off,
    this.sleepRemaining,
    this.errorMessage,
  });

  CurrentPlayerState copyWith({
    SongModel? currentSong,
    List<SongModel>? playlist,
    int? currentIndex,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    bool? isShuffle,
    LoopMode? loopMode,
    Duration? sleepRemaining,
    String? errorMessage,
    bool clearCurrentSong = false,
    bool clearSleepRemaining = false,
    bool clearError = false,
  }) {
    return CurrentPlayerState(
      currentSong: clearCurrentSong ? null : (currentSong ?? this.currentSong),
      playlist: playlist ?? this.playlist,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      isShuffle: isShuffle ?? this.isShuffle,
      loopMode: loopMode ?? this.loopMode,
      sleepRemaining: clearSleepRemaining
          ? null
          : (sleepRemaining ?? this.sleepRemaining),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final playerNotifierProvider =
    StateNotifierProvider<PlayerNotifier, CurrentPlayerState>((ref) {
      final playerService = ref.watch(audioPlayerServiceProvider);
      final prefs = ref.watch(sharedPrefsServiceProvider);
      final repo = ref.watch(musicRepositoryProvider);
      final notifier = PlayerNotifier(playerService, prefs, repo, ref);
      return notifier;
    });

class PlayerNotifier extends StateNotifier<CurrentPlayerState> {
  final AudioPlayerService _playerService;
  final SharedPrefsService _prefs;
  final MusicRepositoryImpl _repo;
  final Ref _ref;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  bool _restoredLastSession = false;

  PlayerNotifier(this._playerService, this._prefs, this._repo, this._ref)
    : super(const CurrentPlayerState()) {
    _initStreams();
  }

  void _initStreams() {
    _subscriptions.add(
      _playerService.playerStateStream.listen((stateEvent) {
        if (!mounted) return;
        state = state.copyWith(isPlaying: stateEvent.playing);
      }),
    );

    _subscriptions.add(
      _playerService.positionStream.listen((pos) {
        if (!mounted) return;
        state = state.copyWith(position: pos);
        if (state.currentSong != null) {
          _prefs.setLastPlayedPositionMsDebounced(pos.inMilliseconds);
        }
      }),
    );

    _subscriptions.add(
      _playerService.durationStream.listen((dur) {
        if (!mounted || dur == null) return;
        state = state.copyWith(duration: dur);
        final current = state.currentSong;
        if (current != null &&
            current.duration <= 0 &&
            dur.inMilliseconds > 0) {
          _repo.updateSongDurationIfNeeded(current.audioId, dur.inMilliseconds);
        }
      }),
    );

    _subscriptions.add(
      _playerService.shuffleModeEnabledStream.listen((isShuffle) {
        if (!mounted) return;
        state = state.copyWith(isShuffle: isShuffle);
      }),
    );

    _subscriptions.add(
      _playerService.loopModeStream.listen((loop) {
        if (!mounted) return;
        state = state.copyWith(loopMode: loop);
      }),
    );

    _subscriptions.add(
      _playerService.playlistStream.listen((playlist) {
        if (!mounted) return;
        state = state.copyWith(playlist: playlist);
      }),
    );

    _subscriptions.add(
      _playerService.currentIndexStream.listen((idx) {
        if (!mounted || idx == null) return;
        _logTrackSelection(
          '[currentIndexStream] idx=$idx currentSong=${state.currentSong?.audioId} '
          'currentIndex=${state.currentIndex} playlistLen=${state.playlist.length}',
        );
        // The service only emits verified events: the active playlist has
        // finished installing and the requested initialIndex has settled, so
        // this index is authoritative for the current playlist.
        final list = state.playlist;
        if (idx < 0 || idx >= list.length) return;
        final song = list[idx];
        if (song.audioId == state.currentSong?.audioId) {
          if (state.currentIndex != idx) {
            _logTrackSelection('[currentIndexStream] MATCH - updating index only to $idx');
            state = state.copyWith(currentIndex: idx);
          }
        } else {
          _logTrackSelection('[currentIndexStream] updating to song=${song.audioId} idx=$idx');
          state = state.copyWith(currentIndex: idx, currentSong: song);
          _prefs.setLastPlayedSongId(song.audioId);
          _repo.recordSongPlay(song.audioId);
          _ref.invalidate(recentlyPlayedSongsProvider);
        }
      }),
    );

    _subscriptions.add(
      _playerService.sleepRemainingStream.listen((remaining) {
        if (!mounted) return;
        if (remaining == null) {
          state = state.copyWith(clearSleepRemaining: true);
          _ref.read(settingsProvider.notifier).setSleepTimer(null);
        } else {
          state = state.copyWith(sleepRemaining: remaining);
        }
      }),
    );

    _subscriptions.add(
      _playerService.errorStream.listen((msg) {
        if (!mounted) return;
        state = state.copyWith(errorMessage: msg);
      }),
    );
  }

  /// Restores the last played track and position at startup without auto-playing.
  Future<void> restoreLastPlayedIfNeeded(List<SongModel> allSongs) async {
    _logTrackSelection('[restoreLastPlayedIfNeeded] START restored=$_restoredLastSession currentSong=${state.currentSong?.audioId} allSongs=${allSongs.length}');
    if (_restoredLastSession || state.currentSong != null || allSongs.isEmpty) {
      _logTrackSelection('[restoreLastPlayedIfNeeded] SKIPPED restored=$_restoredLastSession');
      return;
    }
    _restoredLastSession = true;

    final lastId = _prefs.getLastPlayedSongId();
    if (lastId == null) {
      _logTrackSelection('[restoreLastPlayedIfNeeded] NO LAST SONG ID');
      return;
    }

    final index = allSongs.indexWhere((s) => s.audioId == lastId);
    if (index < 0) {
      _logTrackSelection('[restoreLastPlayedIfNeeded] LAST SONG NOT FOUND id=$lastId');
      return;
    }

    final song = allSongs[index];
    if (!_repo.isSongPlayable(song)) {
      _logTrackSelection('[restoreLastPlayedIfNeeded] LAST SONG NOT PLAYABLE id=$lastId');
      return;
    }

    final lastPosMs = _prefs.getLastPlayedPositionMs();
    final initialPosition = lastPosMs > 0
        ? Duration(milliseconds: lastPosMs)
        : Duration.zero;

    // Gate native index events until this playlist has been installed.
    _playerService.beginPlaylistSelection();

    state = state.copyWith(
      currentSong: song,
      playlist: allSongs,
      currentIndex: index,
      position: initialPosition,
      duration: Duration(milliseconds: song.duration),
    );

    await _playerService.setPlaylist(
      allSongs,
      index,
      initialPosition: initialPosition,
      autoPlay: false,
    );
  }

  Future<void> playSong(SongModel song, {List<SongModel>? playlist}) async {
    _logTrackSelection('[playSong] START songId=${song.audioId} songTitle="${song.title}" playlistProvided=${playlist != null} currentSong=${state.currentSong?.audioId}', start: DateTime.now());
    if (!_repo.isSongPlayable(song)) {
      state = state.copyWith(
        errorMessage: 'فایل "${song.title}" یافت نشد یا حذف شده است.',
      );
      _logTrackSelection('[playSong] NOT PLAYABLE songId=${song.audioId}');
      return;
    }

    final list = (playlist != null && playlist.isNotEmpty) ? playlist : [song];
    final index = list.indexWhere((s) => s.audioId == song.audioId);
    final resolvedIndex = index >= 0 ? index : 0;

    // Gate native index events immediately (before the optimistic UI update)
    // until the new playlist is installed and settles on resolvedIndex.
    _playerService.beginPlaylistSelection();

    state = state.copyWith(
      currentSong: song,
      playlist: list,
      currentIndex: resolvedIndex,
      clearError: true,
    );
    _logTrackSelection('[playSong] optimistic state updated songId=${song.audioId} index=$resolvedIndex');

    await _prefs.setLastPlayedSongId(song.audioId);
    await _prefs.setLastPlayedPositionMs(0);
    await _repo.recordSongPlay(song.audioId);
    _ref.invalidate(recentlyPlayedSongsProvider);

    _logTrackSelection('[playSong] calling setPlaylist');
    await _playerService.setPlaylist(list, resolvedIndex);
    _logTrackSelection(
      '[playSong] setPlaylist returned installed=${_playerService.isPlaylistInstalled} '
      'songId=${state.currentSong?.audioId} index=${state.currentIndex}',
    );
  }

  Future<void> addToQueue(SongModel song) async {
    if (!_repo.isSongPlayable(song)) {
      state = state.copyWith(
        errorMessage: 'فایل "${song.title}" یافت نشد یا حذف شده است.',
      );
      return;
    }
    await _playerService.addToQueue(song);
  }

  Future<void> playPause() async {
    if (state.isPlaying) {
      await _playerService.pause();
    } else {
      await _playerService.play();
    }
  }

  Future<void> stopAndDismiss() async {
    await _playerService.stop();
    await _prefs.setLastPlayedPositionMs(0);
    state = state.copyWith(
      isPlaying: false,
      position: Duration.zero,
      clearCurrentSong: true,
      clearSleepRemaining: true,
    );
  }

  Future<void> next() async {
    await _playerService.seekToNext();
  }

  Future<void> skipToIndex(int index) async {
    await _playerService.skipToIndex(index);
  }

  Future<void> previous() async {
    await _playerService.seekToPrevious();
  }

  Future<void> seek(Duration pos) async {
    await _playerService.seek(pos);
    await _prefs.setLastPlayedPositionMs(pos.inMilliseconds);
  }

  Future<void> toggleShuffle() async {
    await _playerService.toggleShuffle();
    await _ref
        .read(settingsProvider.notifier)
        .setShuffleEnabled(_playerService.player.shuffleModeEnabled);
  }

  Future<void> toggleLoopMode() async {
    await _playerService.toggleLoopMode();
    await _ref
        .read(settingsProvider.notifier)
        .setLoopModeIndex(_playerService.player.loopMode.index);
  }

  /// Keeps the playback queue and current-player state consistent after a
  /// song's physical file and library record have been deleted.
  Future<void> removeDeletedSongFromQueue(int audioId) async {
    final playlist = state.playlist;
    final removedIndex = playlist.indexWhere((s) => s.audioId == audioId);
    final wasCurrent = state.currentSong?.audioId == audioId;
    if (removedIndex < 0) {
      if (wasCurrent) {
        await _playerService.removeTrackFromQueue(
          audioId,
          isCurrent: true,
          wasPlaying: false,
        );
        await _prefs.setLastPlayedPositionMs(0);
        await _prefs.setLastPlayedSongId(null);
        if (!mounted) return;
        state = state.copyWith(
          currentIndex: 0,
          isPlaying: false,
          position: Duration.zero,
          duration: Duration.zero,
          clearCurrentSong: true,
        );
      }
      return;
    }

    final remaining = List<SongModel>.from(playlist)..removeAt(removedIndex);
    if (!wasCurrent) {
      final newIndex = state.currentIndex > removedIndex
          ? state.currentIndex - 1
          : state.currentIndex;
      final clampedIndex = newIndex
          .clamp(0, remaining.isEmpty ? 0 : remaining.length - 1)
          .toInt();
      state = state.copyWith(
        playlist: remaining,
        currentIndex: clampedIndex,
      );
      await _playerService.removeTrackFromQueue(
        audioId,
        isCurrent: false,
        wasPlaying: state.isPlaying,
      );
    } else if (remaining.isEmpty) {
      await _playerService.removeTrackFromQueue(
        audioId,
        isCurrent: true,
        wasPlaying: false,
      );
      await _prefs.setLastPlayedPositionMs(0);
      await _prefs.setLastPlayedSongId(null);
      if (!mounted) return;
      state = state.copyWith(
        playlist: const [],
        currentIndex: 0,
        isPlaying: false,
        position: Duration.zero,
        duration: Duration.zero,
        clearCurrentSong: true,
      );
    } else {
      final wasPlaying = state.isPlaying;
      final nextIndex = removedIndex.clamp(0, remaining.length - 1).toInt();
      final nextSong = remaining[nextIndex];
      await _prefs.setLastPlayedPositionMs(0);
      await _prefs.setLastPlayedSongId(nextSong.audioId);
      if (!mounted) return;
      state = state.copyWith(
        playlist: remaining,
        currentIndex: nextIndex,
        currentSong: nextSong,
        position: Duration.zero,
        duration: Duration(milliseconds: nextSong.duration),
      );
      await _playerService.removeTrackFromQueue(
        audioId,
        isCurrent: true,
        wasPlaying: wasPlaying,
      );
    }
  }

  Future<void> toggleFavoriteForSong(int audioId) async {
    final newFav = await _repo.toggleFavorite(audioId);
    final updatedPlaylist = state.playlist.map((s) {
      if (s.audioId == audioId) {
        s.isFavorite = newFav;
      }
      return s;
    }).toList();

    final current = state.currentSong;
    if (current != null && current.audioId == audioId) {
      current.isFavorite = newFav;
      state = state.copyWith(currentSong: current, playlist: updatedPlaylist);
    } else {
      state = state.copyWith(playlist: updatedPlaylist);
    }

    _ref.invalidate(songsListProvider);
    _ref.invalidate(favoriteSongsProvider);
  }

  void updateSongMetadata(
    int audioId, {
    required String title,
    required String artist,
  }) {
    final updatedPlaylist = state.playlist.map((s) {
      if (s.audioId == audioId) {
        s.title = title;
        s.artist = artist;
      }
      return s;
    }).toList();

    final current = state.currentSong;
    if (current != null && current.audioId == audioId) {
      current.title = title;
      current.artist = artist;
      state = state.copyWith(currentSong: current, playlist: updatedPlaylist);
    } else {
      state = state.copyWith(playlist: updatedPlaylist);
    }
  }

  void setSleepTimer(int? minutes) {
    _playerService.setSleepTimer(minutes);
    _ref.read(settingsProvider.notifier).setSleepTimer(minutes);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  Future<void> flushPlaybackPosition() async {
    await _prefs.setLastPlayedPositionMs(state.position.inMilliseconds);
  }

  @override
  void dispose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
    super.dispose();
  }
}
