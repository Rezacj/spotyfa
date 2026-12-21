import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/constants/app_constants.dart';
import 'package:spotyfa/data/datasources/local/audio_player_service.dart';
import 'package:spotyfa/data/datasources/local/shared_prefs_service.dart';
import 'package:spotyfa/data/models/album_model.dart';
import 'package:spotyfa/data/models/artist_model.dart';
import 'package:spotyfa/data/models/settings_model.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/data/repositories/music_repository_impl.dart';

final songsListProvider = FutureProvider<List<SongModel>>((ref) async {
  final repo = ref.watch(musicRepositoryProvider);
  return await repo.getSongs();
});

final albumsListProvider = FutureProvider<List<AlbumModel>>((ref) async {
  final repo = ref.watch(musicRepositoryProvider);
  return await repo.getAlbums();
});

final artistsListProvider = FutureProvider<List<ArtistModel>>((ref) async {
  final repo = ref.watch(musicRepositoryProvider);
  return await repo.getArtists();
});

final favoriteSongsProvider = FutureProvider<List<SongModel>>((ref) async {
  final repo = ref.watch(musicRepositoryProvider);
  return await repo.getFavoriteSongs();
});

final recentlyPlayedSongsProvider = FutureProvider<List<SongModel>>((
  ref,
) async {
  final repo = ref.watch(musicRepositoryProvider);
  return await repo.getRecentlyPlayedSongs(limit: 15);
});

final searchQueryProvider = StateProvider<String>((ref) => '');

final filteredSongsProvider = Provider<List<SongModel>>((ref) {
  final query = ref.watch(searchQueryProvider).trim().toLowerCase();
  final songsAsync = ref.watch(songsListProvider);

  return songsAsync.maybeWhen(
    data: (songs) {
      if (query.isEmpty) return songs;
      return songs.where((s) {
        return s.title.toLowerCase().contains(query) ||
            s.artist.toLowerCase().contains(query) ||
            s.album.toLowerCase().contains(query);
      }).toList();
    },
    orElse: () => const [],
  );
});

final settingsProvider = StateNotifierProvider<SettingsNotifier, SettingsModel>(
  (ref) {
    final prefs = ref.watch(sharedPrefsServiceProvider);
    AudioPlayerService? playerService;
    try {
      playerService = ref.watch(audioPlayerServiceProvider);
    } catch (_) {
      playerService = null;
    }
    return SettingsNotifier(prefs, playerService);
  },
);

class SettingsNotifier extends StateNotifier<SettingsModel> {
  final SharedPrefsService _prefs;
  final AudioPlayerService? _playerService;

  SettingsNotifier(this._prefs, this._playerService)
    : super(_prefs.getSettings());

  Future<void> setOnboardingCompleted(bool value) async {
    await _prefs.setOnboardingCompleted(value);
    state = state.copyWith(onboardingCompleted: value);
  }

  Future<void> setPermissionGranted(bool value) async {
    await _prefs.setPermissionGranted(value);
    state = state.copyWith(permissionGranted: value);
  }

  Future<void> setUserName(String name) async {
    await _prefs.setUserName(name);
    state = state.copyWith(userName: name);
  }

  Future<void> setGlassEffectEnabled(bool value) async {
    await _prefs.setGlassEffectEnabled(value);
    state = state.copyWith(glassEffectEnabled: value);
  }

  Future<void> setLocaleCode(String code) async {
    await _prefs.setLocaleCode(code);
    state = state.copyWith(localeCode: code);
  }

  Future<void> setMusicFolderPath(String? path) async {
    final normalized = path?.trim();
    final value = (normalized == null || normalized.isEmpty)
        ? null
        : normalized;
    await _prefs.setMusicFolderPath(value);
    state = value == null
        ? state.copyWith(clearMusicFolderPath: true)
        : state.copyWith(musicFolderPath: value);
  }

  void setSleepTimer(int? minutes) {
    if (minutes == null) {
      state = state.copyWith(clearSleepTimer: true);
    } else {
      state = state.copyWith(sleepTimerMinutes: minutes);
    }
  }

  Future<void> setEqEnabled(bool enabled) async {
    state = state.copyWith(eqEnabled: enabled);
    await _playerService?.applyDspSettings(state);
    await _persistEq(debounce: false);
  }

  Future<void> applyEqPreset(String presetId) async {
    final preset = AppConstants.equalizerPresets.firstWhere(
      (p) => p.id == presetId,
      orElse: () => AppConstants.equalizerPresets.first,
    );
    state = state.copyWith(
      eqEnabled: true,
      eqPreset: preset.id,
      eqBands: List<double>.from(preset.bands),
    );
    await _playerService?.applyDspSettings(state);
    await _persistEq(debounce: false);
  }

  Future<void> setEqBandGain(int index, double gainDb) async {
    if (index < 0 || index >= 5) return;
    final updated = List<double>.from(state.eqBands);
    updated[index] = gainDb.clamp(-12.0, 12.0);
    state = state.copyWith(
      eqEnabled: true,
      eqPreset: 'custom',
      eqBands: updated,
    );
    await _playerService?.applyDspSettings(state);
    await _persistEq(debounce: true);
  }

  Future<void> setBassEnabled(bool enabled) async {
    state = state.copyWith(bassEnabled: enabled);
    await _playerService?.applyDspSettings(state);
    await _persistEq(debounce: false);
  }

  Future<void> setBassLevel(double levelDb) async {
    state = state.copyWith(bassLevel: levelDb.clamp(-12.0, 12.0));
    await _playerService?.applyDspSettings(state);
    await _persistEq(debounce: true);
  }

  Future<void> setVocalClarityEnabled(bool enabled) async {
    state = state.copyWith(vocalClarityEnabled: enabled);
    await _playerService?.applyDspSettings(state);
    await _persistEq(debounce: false);
  }

  Future<void> setVocalClarityLevel(double level) async {
    state = state.copyWith(vocalClarityLevel: level.clamp(0.0, 1.0));
    await _playerService?.applyDspSettings(state);
    await _persistEq(debounce: true);
  }

  Future<void> resetEqualizer() async {
    state = state.copyWith(
      eqEnabled: true,
      eqPreset: 'flat',
      eqBands: const [0.0, 0.0, 0.0, 0.0, 0.0],
      bassEnabled: false,
      bassLevel: 0.0,
      vocalClarityEnabled: false,
      vocalClarityLevel: 0.65,
    );
    await _playerService?.applyDspSettings(state);
    await _persistEq(debounce: false);
  }

  Future<void> setPlaybackVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    state = state.copyWith(playbackVolume: clamped);
    await _playerService?.setVolume(clamped);
    await _prefs.setPlaybackVolume(clamped);
  }

  Future<void> setShuffleEnabled(bool value) async {
    state = state.copyWith(shuffleEnabled: value);
    await _prefs.setShuffleEnabled(value);
  }

  Future<void> setLoopModeIndex(int index) async {
    state = state.copyWith(loopModeIndex: index);
    await _prefs.setLoopModeIndex(index);
  }

  Future<void> _persistEq({required bool debounce}) async {
    await _prefs.saveEqSettings(
      eqEnabled: state.eqEnabled,
      eqPreset: state.eqPreset,
      eqBands: state.eqBands,
      bassEnabled: state.bassEnabled,
      bassLevel: state.bassLevel,
      vocalClarityEnabled: state.vocalClarityEnabled,
      vocalClarityLevel: state.vocalClarityLevel,
      debounce: debounce,
    );
  }
}
