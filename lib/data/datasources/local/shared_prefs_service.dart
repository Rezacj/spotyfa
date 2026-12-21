import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spotyfa/core/constants/app_constants.dart';
import 'package:spotyfa/data/models/settings_model.dart';

final sharedPrefsServiceProvider = Provider<SharedPrefsService>((ref) {
  throw UnimplementedError();
});

class SharedPrefsService {
  SharedPreferences? _prefs;
  Timer? _positionDebounceTimer;
  Timer? _dspDebounceTimer;
  int? _pendingPositionMs;
  Future<void> Function()? _pendingDspWrite;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  SharedPreferences get _store {
    final prefs = _prefs;
    if (prefs == null) {
      throw StateError('SharedPrefsService must be initialized before use.');
    }
    return prefs;
  }

  SettingsModel getSettings() {
    if (_prefs == null) {
      return const SettingsModel();
    }

    final rawBands = _store.getString(AppConstants.prefEqBands);
    List<double> bands = const [0.0, 0.0, 0.0, 0.0, 0.0];
    if (rawBands != null && rawBands.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawBands) as List<dynamic>;
        if (decoded.length == 5) {
          bands = decoded
              .map((e) => (e as num).toDouble().clamp(-12.0, 12.0))
              .toList();
        }
      } catch (_) {
        bands = const [0.0, 0.0, 0.0, 0.0, 0.0];
      }
    }

    return SettingsModel(
      onboardingCompleted:
          _store.getBool(AppConstants.prefOnboardingCompleted) ?? false,
      permissionGranted:
          _store.getBool(AppConstants.prefPermissionGranted) ?? false,
      userName: _store.getString(AppConstants.prefUserName) ?? '',
      glassEffectEnabled: _store.getBool(AppConstants.prefGlassEffect) ?? false,
      localeCode: _store.getString(AppConstants.prefLocaleCode) ?? 'fa',
      musicFolderPath: _store.getString(AppConstants.prefMusicFolderPath),
      eqEnabled: _store.getBool(AppConstants.prefEqEnabled) ?? true,
      eqPreset: _store.getString(AppConstants.prefEqPreset) ?? 'flat',
      eqBands: bands,
      bassEnabled: _store.getBool(AppConstants.prefBassEnabled) ?? false,
      bassLevel: (_store.getDouble(AppConstants.prefBassLevel) ?? 0.0).clamp(
        -12.0,
        12.0,
      ),
      vocalClarityEnabled:
          _store.getBool(AppConstants.prefVocalClarityEnabled) ?? false,
      vocalClarityLevel:
          (_store.getDouble(AppConstants.prefVocalClarityLevel) ?? 0.65).clamp(
            0.0,
            1.0,
          ),
      shuffleEnabled: _store.getBool(AppConstants.prefShuffleEnabled) ?? false,
      loopModeIndex: (_store.getInt(AppConstants.prefLoopMode) ?? 0).clamp(
        0,
        2,
      ),
      playbackVolume: (_store.getDouble(AppConstants.prefPlaybackVolume) ?? 1.0)
          .clamp(0.0, 1.0),
    );
  }

  Future<void> setOnboardingCompleted(bool value) async {
    await _store.setBool(AppConstants.prefOnboardingCompleted, value);
  }

  Future<void> setPermissionGranted(bool value) async {
    await _store.setBool(AppConstants.prefPermissionGranted, value);
  }

  Future<void> setUserName(String name) async {
    await _store.setString(AppConstants.prefUserName, name);
  }

  Future<void> setGlassEffectEnabled(bool value) async {
    await _store.setBool(AppConstants.prefGlassEffect, value);
  }

  Future<void> setLocaleCode(String code) async {
    await _store.setString(AppConstants.prefLocaleCode, code);
  }

  Future<void> setMusicFolderPath(String? path) async {
    if (path == null || path.trim().isEmpty) {
      await _store.remove(AppConstants.prefMusicFolderPath);
    } else {
      await _store.setString(AppConstants.prefMusicFolderPath, path.trim());
    }
  }

  Future<void> setShuffleEnabled(bool value) async {
    await _store.setBool(AppConstants.prefShuffleEnabled, value);
  }

  Future<void> setLoopModeIndex(int index) async {
    await _store.setInt(AppConstants.prefLoopMode, index.clamp(0, 2));
  }

  Future<void> setPlaybackVolume(double volume) async {
    await _store.setDouble(
      AppConstants.prefPlaybackVolume,
      volume.clamp(0.0, 1.0),
    );
  }

  Future<void> saveEqSettings({
    required bool eqEnabled,
    required String eqPreset,
    required List<double> eqBands,
    required bool bassEnabled,
    required double bassLevel,
    required bool vocalClarityEnabled,
    required double vocalClarityLevel,
    bool debounce = false,
  }) async {
    Future<void> write() async {
      _pendingDspWrite = null;
      await Future.wait([
        _store.setBool(AppConstants.prefEqEnabled, eqEnabled),
        _store.setString(AppConstants.prefEqPreset, eqPreset),
        _store.setString(AppConstants.prefEqBands, jsonEncode(eqBands)),
        _store.setBool(AppConstants.prefBassEnabled, bassEnabled),
        _store.setDouble(AppConstants.prefBassLevel, bassLevel),
        _store.setBool(
          AppConstants.prefVocalClarityEnabled,
          vocalClarityEnabled,
        ),
        _store.setDouble(AppConstants.prefVocalClarityLevel, vocalClarityLevel),
      ]);
    }

    _dspDebounceTimer?.cancel();
    if (!debounce) {
      await write();
      return;
    }

    _pendingDspWrite = write;
    _dspDebounceTimer = Timer(const Duration(milliseconds: 220), () {
      write();
    });
  }

  Future<void> setLastPlayedSongId(int? audioId) async {
    if (audioId == null) {
      await _store.remove(AppConstants.prefLastPlayedSongId);
    } else {
      await _store.setInt(AppConstants.prefLastPlayedSongId, audioId);
    }
  }

  int? getLastPlayedSongId() {
    return _prefs?.getInt(AppConstants.prefLastPlayedSongId);
  }

  void setLastPlayedPositionMsDebounced(int positionMs) {
    _pendingPositionMs = positionMs;
    _positionDebounceTimer?.cancel();
    _positionDebounceTimer = Timer(const Duration(seconds: 2), () {
      final value = _pendingPositionMs;
      _pendingPositionMs = null;
      if (value != null) {
        _prefs?.setInt(AppConstants.prefLastPlayedPositionMs, value);
      }
    });
  }

  Future<void> setLastPlayedPositionMs(int positionMs) async {
    _positionDebounceTimer?.cancel();
    _pendingPositionMs = null;
    await _store.setInt(AppConstants.prefLastPlayedPositionMs, positionMs);
  }

  int getLastPlayedPositionMs() {
    return _prefs?.getInt(AppConstants.prefLastPlayedPositionMs) ?? 0;
  }

  Future<void> setLastScanTimestamp(int timestampMs) async {
    await _store.setInt(AppConstants.prefLastScanTimestamp, timestampMs);
  }

  int? getLastScanTimestamp() {
    return _prefs?.getInt(AppConstants.prefLastScanTimestamp);
  }

  /// Flushes any debounced EQ or playback position writes immediately.
  Future<void> flushPendingWrites() async {
    _positionDebounceTimer?.cancel();
    _dspDebounceTimer?.cancel();

    final dspWrite = _pendingDspWrite;
    _pendingDspWrite = null;
    if (dspWrite != null) {
      await dspWrite();
    }

    final pendingPos = _pendingPositionMs;
    _pendingPositionMs = null;
    if (pendingPos != null && _prefs != null) {
      await _prefs!.setInt(AppConstants.prefLastPlayedPositionMs, pendingPos);
    }
  }

  void dispose() {
    _positionDebounceTimer?.cancel();
    _dspDebounceTimer?.cancel();
  }
}
