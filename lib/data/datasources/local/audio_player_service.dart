import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:spotyfa/core/audio/audio_dsp_processor.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/data/models/settings_model.dart';
import 'package:spotyfa/data/models/song_model.dart';

/// Diagnostic helper for AudioPlayerService initialization
void _logInit(String message, {DateTime? start}) {
  final elapsed = start != null
      ? DateTime.now().difference(start).inMilliseconds
      : 0;
  debugPrint('AUDIO_INIT_DEBUG: $message (${elapsed}ms)');
}

void _logInitError(
  String message,
  Object error,
  StackTrace stackTrace, {
  DateTime? start,
}) {
  final elapsed = start != null
      ? DateTime.now().difference(start).inMilliseconds
      : 0;
  debugPrint('AUDIO_INIT_DEBUG ERROR: $message (${elapsed}ms) - $error');
  debugPrint('AUDIO_INIT_DEBUG STACK: $stackTrace');
}

final audioPlayerServiceProvider = Provider<AudioPlayerService>((ref) {
  throw UnimplementedError('AudioPlayerService must be overridden in main');
});

class AudioPlayerService {
  final AndroidEqualizer _equalizer = AndroidEqualizer();
  final AndroidLoudnessEnhancer _loudnessEnhancer = AndroidLoudnessEnhancer();
  late final AudioPlayer _player;

  SpotyFaAudioHandler? _audioHandler;
  AudioSession? _audioSession;
  StreamSubscription<void>? _noisySub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<PlaybackEvent>? _playbackErrorSub;

  Timer? _sleepTimer;
  Timer? _sleepTickTimer;
  final StreamController<Duration?> _sleepRemainingController =
      StreamController<Duration?>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();
  final StreamController<List<SongModel>> _playlistStreamController =
      StreamController<List<SongModel>>.broadcast();

  List<SongModel> _currentPlaylist = [];
  SettingsModel? _latestSettings;
  double _userVolume = 1.0;
  bool _resumeAfterInterruption = false;
  bool _isInitialized = false;
  bool _isDisposed = false;
  DateTime? _sleepTargetTime;

  /// Pending DSP settings to apply when the audio player becomes active.
  /// This avoids blocking startup on native Equalizer parameter queries
  /// which require an active audio session.
  SettingsModel? _pendingDspSettings;

  /// Whether DSP initialization has been attempted for the current session.
  bool _dspInitialized = false;

  StreamSubscription<PlayerState>? _playerStateSub;

  AudioPlayerService() {
    _player = AudioPlayer(
      audioPipeline: AudioPipeline(
        androidAudioEffects: [_equalizer, _loudnessEnhancer],
      ),
    );
  }

  AudioPlayer get player => _player;
  List<SongModel> get currentPlaylist => _currentPlaylist;

  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<bool> get shuffleModeEnabledStream => _player.shuffleModeEnabledStream;
  Stream<LoopMode> get loopModeStream => _player.loopModeStream;
  Stream<int?> get currentIndexStream => _player.currentIndexStream;
  Stream<Duration?> get sleepRemainingStream =>
      _sleepRemainingController.stream;
  Stream<String> get errorStream => _errorController.stream;
  Stream<List<SongModel>> get playlistStream =>
      _playlistStreamController.stream;

  bool get _isEnglish => _latestSettings?.localeCode == 'en';

  Future<void> init({SettingsModel? initialSettings}) async {
    if (_isInitialized) return;
    _isInitialized = true;
    if (initialSettings != null) {
      _latestSettings = initialSettings;
    }

    // Configure native audio session & interruption handling
    final initStart = DateTime.now();
    _logInit('init() started', start: initStart);

    _logInit('AudioSession.instance', start: initStart);
    final sessionStart = DateTime.now();
    try {
      _audioSession = await AudioSession.instance;
      _logInit('AudioSession.instance completed', start: sessionStart);
    } on MissingPluginException catch (e, st) {
      _logInitError(
        'AudioSession.instance MissingPluginException',
        e,
        st,
        start: sessionStart,
      );
    } catch (e, st) {
      _logInitError('AudioSession.instance error', e, st, start: sessionStart);
    }

    _logInit('AudioSession.configure', start: initStart);
    final configureStart = DateTime.now();
    try {
      await _audioSession!.configure(const AudioSessionConfiguration.music());
      _logInit('AudioSession.configure completed', start: configureStart);
    } on MissingPluginException catch (e, st) {
      _logInitError(
        'AudioSession.configure MissingPluginException',
        e,
        st,
        start: configureStart,
      );
    } catch (e, st) {
      _logInitError(
        'AudioSession.configure error',
        e,
        st,
        start: configureStart,
      );
    }

    try {
      _noisySub = _audioSession!.becomingNoisyEventStream.listen((_) {
        pause();
      });

      _interruptionSub = _audioSession!.interruptionEventStream.listen((event) {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _player.setVolume((_userVolume * 0.3).clamp(0.0, 1.0));
              break;
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              _resumeAfterInterruption = _player.playing;
              pause();
              break;
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _player.setVolume(_userVolume);
              break;
            case AudioInterruptionType.pause:
              if (_resumeAfterInterruption) {
                _resumeAfterInterruption = false;
                play();
              }
              break;
            case AudioInterruptionType.unknown:
              _resumeAfterInterruption = false;
              break;
          }
        }
      });
    } on MissingPluginException {
      // Headless unit/widget test environment
    } catch (_) {
      // Continue gracefully without crashing playback
    }

    // Initialize native Android MediaStyle notification & lock-screen handler
    _logInit('AudioService.init', start: initStart);
    final audioServiceStart = DateTime.now();
    try {
      _audioHandler = await AudioService.init(
        builder: () => SpotyFaAudioHandler(service: this),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.spotyfa.app.channel.audio',
          androidNotificationChannelName: 'SpotyFa Music Playback',
          androidNotificationChannelDescription:
              'Background music playback and lock-screen controls',
          androidNotificationIcon: 'drawable/ic_stat_music_note',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
          androidShowNotificationBadge: true,
        ),
      );
      _logInit('AudioService.init completed', start: audioServiceStart);
    } on MissingPluginException catch (e, st) {
      _logInitError(
        'AudioService.init MissingPluginException',
        e,
        st,
        start: audioServiceStart,
      );
    } catch (e, st) {
      _logInitError('AudioService.init error', e, st, start: audioServiceStart);
    }

    _logInit('Setting up playbackErrorSub', start: initStart);
    _playbackErrorSub = _player.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        _emitFriendlyError(error);
      },
    );
    _logInit('playbackErrorSub done', start: initStart);

    if (initialSettings != null) {
      _logInit('Calling restorePreferences', start: initStart);
      await restorePreferences(initialSettings);
      _logInit('restorePreferences completed', start: initStart);
    }

    _logInit('init() completed', start: initStart);
  }

  Future<void> restorePreferences(SettingsModel settings) async {
    final start = DateTime.now();
    _logInit('restorePreferences started', start: start);

    _latestSettings = settings;
    _userVolume = settings.playbackVolume.clamp(0.0, 1.0);
    _logInit(
      'Settings: eqEnabled=${settings.eqEnabled}, bassEnabled=${settings.bassEnabled}, vocalClarityEnabled=${settings.vocalClarityEnabled}',
      start: start,
    );

    _logInit('_player.setVolume', start: start);
    final volStart = DateTime.now();
    try {
      await _player.setVolume(_userVolume);
      _logInit('_player.setVolume completed', start: volStart);
    } catch (e, st) {
      _logInitError('_player.setVolume error', e, st, start: volStart);
    }

    _logInit('_player.setShuffleModeEnabled', start: start);
    final shuffleStart = DateTime.now();
    try {
      await _player.setShuffleModeEnabled(settings.shuffleEnabled);
      _logInit('_player.setShuffleModeEnabled completed', start: shuffleStart);
    } catch (e, st) {
      _logInitError(
        '_player.setShuffleModeEnabled error',
        e,
        st,
        start: shuffleStart,
      );
    }

    _logInit('_player.setLoopMode', start: start);
    final loopStart = DateTime.now();
    try {
      final loop = LoopMode
          .values[settings.loopModeIndex.clamp(0, LoopMode.values.length - 1)];
      await _player.setLoopMode(loop);
      _logInit('_player.setLoopMode completed', start: loopStart);
    } catch (e, st) {
      _logInitError('_player.setLoopMode error', e, st, start: loopStart);
    }

    // Store DSP settings for lazy initialization when player becomes active.
    // Do NOT await applyDspSettings here — it would block on _equalizer.parameters
    // which requires an active audio session (i.e., playback started).
    _pendingDspSettings = settings;

    // Set up lazy DSP initialization on player state changes
    _setupLazyDspInitialization();

    _logInit('restorePreferences completed (DSP deferred)', start: start);
  }

  /// Sets up a listener to initialize DSP when the player becomes active.
  void _setupLazyDspInitialization() {
    if (_playerStateSub != null) return; // Already set up

    // Check current state immediately in case player is already ready
    final currentState = _player.playerState;
    if (currentState.processingState == ProcessingState.ready &&
        !_dspInitialized &&
        _pendingDspSettings != null) {
      _logInit('Player already ready — initializing DSP immediately');
      final settings = _pendingDspSettings!;
      _pendingDspSettings = null;
      unawaited(
        applyDspSettings(settings).then((_) {
          _dspInitialized = true;
          _logInit('Immediate DSP initialization completed');
        }),
      );
    }

    _playerStateSub = _player.playerStateStream.listen(
      (state) {
        if (state.processingState == ProcessingState.ready &&
            !_dspInitialized &&
            _pendingDspSettings != null) {
          _logInit('Player ready — initializing DSP lazily');
          final settings = _pendingDspSettings!;
          _pendingDspSettings = null;
          // Fire-and-forget; errors are logged inside applyDspSettings
          unawaited(
            applyDspSettings(settings).then((_) {
              _dspInitialized = true;
              _logInit('Lazy DSP initialization completed');
            }),
          );
        }
      },
      onError: (e, st) {
        _logInitError('Player state stream error', e, st);
      },
    );
  }

  Future<void> applyDspSettings(SettingsModel settings) async {
    final start = DateTime.now();
    _logInit('applyDspSettings started', start: start);
    _logInit(
      'Settings: eqEnabled=${settings.eqEnabled}, bassEnabled=${settings.bassEnabled}, vocalClarityEnabled=${settings.vocalClarityEnabled}',
      start: start,
    );

    _latestSettings = settings;
    final anyDspActive =
        settings.eqEnabled ||
        settings.bassEnabled ||
        settings.vocalClarityEnabled;

    try {
      if (anyDspActive) {
        _logInit('_equalizer.setEnabled(true)', start: start);
        final eqEnableStart = DateTime.now();
        try {
          await _equalizer.setEnabled(true);
          _logInit(
            '_equalizer.setEnabled(true) completed',
            start: eqEnableStart,
          );
        } catch (e, st) {
          _logInitError(
            '_equalizer.setEnabled(true) error',
            e,
            st,
            start: eqEnableStart,
          );
        }

        _logInit('_equalizer.parameters (with timeout)', start: start);
        final paramsStart = DateTime.now();
        AndroidEqualizerParameters? params;
        try {
          // Timeout after 3 seconds to prevent indefinite hang if
          // the audio session is not yet fully ready.
          // Use a Completer-based timeout since timeout() callback can't return null.
          final completer = Completer<AndroidEqualizerParameters?>();
          final timer = Timer(const Duration(seconds: 3), () {
            if (!completer.isCompleted) {
              _logInit(
                '_equalizer.parameters TIMEOUT — DSP skipped this cycle',
              );
              completer.complete(null);
            }
          });
          try {
            final result = await _equalizer.parameters;
            if (!completer.isCompleted) {
              completer.complete(result);
            }
          } catch (e, st) {
            if (!completer.isCompleted) {
              completer.completeError(e, st);
            }
          } finally {
            timer.cancel();
          }
          params = await completer.future;
          if (params == null) {
            // Timeout occurred; disable EQ to avoid leaving it in half-initialized state
            try {
              await _equalizer.setEnabled(false);
            } catch (_) {}
            _logInit('DSP initialization aborted due to timeout');
            return;
          }
          _logInit(
            '_equalizer.parameters completed: ${params.bands.length} bands, minDb=${params.minDecibels}, maxDb=${params.maxDecibels}',
            start: paramsStart,
          );
        } catch (e, st) {
          _logInitError(
            '_equalizer.parameters error',
            e,
            st,
            start: paramsStart,
          );
          return; // Skip DSP this cycle
        }

        _logInit('AudioDspProcessor.compute', start: start);
        final dspStart = DateTime.now();
        final dsp = AudioDspProcessor.compute(
          userBandsDb: settings.eqBands,
          eqEnabled: settings.eqEnabled,
          bassEnabled: settings.bassEnabled,
          bassLevelDb: settings.bassLevel,
          vocalClarityEnabled: settings.vocalClarityEnabled,
          vocalClarityLevel: settings.vocalClarityLevel,
          hardwareMinDb: params.minDecibels,
          hardwareMaxDb: params.maxDecibels,
        );
        _logInit(
          'AudioDspProcessor.compute completed: effectiveBandsDb=${dsp.effectiveBandsDb}, loudnessCompensationDb=${dsp.loudnessCompensationDb}',
          start: dspStart,
        );

        for (var i = 0; i < params.bands.length; i++) {
          final band = params.bands[i];
          _logInit(
            'band[$i].setGain centerFreq=${band.centerFrequency}',
            start: start,
          );
          final bandStart = DateTime.now();
          try {
            // AndroidEqualizerBand.centerFrequency is already in Hz (double)
            final targetGain = AudioDspProcessor.interpolateGainForFrequencyHz(
              band.centerFrequency,
              dsp.effectiveBandsDb,
            ).clamp(params.minDecibels, params.maxDecibels);
            _logInit('band[$i] targetGain=$targetGain', start: start);
            await band.setGain(targetGain);
            _logInit('band[$i].setGain completed', start: bandStart);
          } catch (e, st) {
            _logInitError('band[$i].setGain error', e, st, start: bandStart);
          }
        }

        final compDb = dsp.loudnessCompensationDb;
        _logInit('loudnessCompensationDb=$compDb', start: start);
        if (compDb > 0.05) {
          _logInit('_loudnessEnhancer.setEnabled(true)', start: start);
          final leEnableStart = DateTime.now();
          try {
            await _loudnessEnhancer.setEnabled(true);
            _logInit(
              '_loudnessEnhancer.setEnabled(true) completed',
              start: leEnableStart,
            );
          } catch (e, st) {
            _logInitError(
              '_loudnessEnhancer.setEnabled(true) error',
              e,
              st,
              start: leEnableStart,
            );
          }

          _logInit('_loudnessEnhancer.setTargetGain($compDb)', start: start);
          final leGainStart = DateTime.now();
          try {
            await _loudnessEnhancer.setTargetGain(compDb);
            _logInit(
              '_loudnessEnhancer.setTargetGain completed',
              start: leGainStart,
            );
          } catch (e, st) {
            _logInitError(
              '_loudnessEnhancer.setTargetGain error',
              e,
              st,
              start: leGainStart,
            );
          }
        } else {
          _logInit('_loudnessEnhancer.setEnabled(false)', start: start);
          final leDisableStart = DateTime.now();
          try {
            await _loudnessEnhancer.setEnabled(false);
            _logInit(
              '_loudnessEnhancer.setEnabled(false) completed',
              start: leDisableStart,
            );
          } catch (e, st) {
            _logInitError(
              '_loudnessEnhancer.setEnabled(false) error',
              e,
              st,
              start: leDisableStart,
            );
          }

          _logInit('_loudnessEnhancer.setTargetGain(0.0)', start: start);
          final leZeroStart = DateTime.now();
          try {
            await _loudnessEnhancer.setTargetGain(0.0);
            _logInit(
              '_loudnessEnhancer.setTargetGain(0.0) completed',
              start: leZeroStart,
            );
          } catch (e, st) {
            _logInitError(
              '_loudnessEnhancer.setTargetGain(0.0) error',
              e,
              st,
              start: leZeroStart,
            );
          }
        }
      } else {
        _logInit('No DSP active - disabling effects', start: start);
        try {
          _logInit('_equalizer.parameters (disable path)', start: start);
          final paramsStart = DateTime.now();
          try {
            final params = await _equalizer.parameters;
            _logInit(
              '_equalizer.parameters completed: ${params.bands.length} bands',
              start: paramsStart,
            );
            for (var i = 0; i < params.bands.length; i++) {
              final band = params.bands[i];
              _logInit('band[$i].setGain(0.0)', start: start);
              final bandStart = DateTime.now();
              try {
                await band.setGain(0.0);
                _logInit('band[$i].setGain(0.0) completed', start: bandStart);
              } catch (e, st) {
                _logInitError(
                  'band[$i].setGain(0.0) error',
                  e,
                  st,
                  start: bandStart,
                );
              }
            }
          } catch (e, st) {
            _logInitError(
              '_equalizer.parameters (disable path) error',
              e,
              st,
              start: paramsStart,
            );
          }
        } catch (_) {
          _logInit('Silent catch in disable path', start: start);
        }

        _logInit('_equalizer.setEnabled(false)', start: start);
        final eqDisableStart = DateTime.now();
        try {
          await _equalizer.setEnabled(false);
          _logInit(
            '_equalizer.setEnabled(false) completed',
            start: eqDisableStart,
          );
        } catch (e, st) {
          _logInitError(
            '_equalizer.setEnabled(false) error',
            e,
            st,
            start: eqDisableStart,
          );
        }

        _logInit('_loudnessEnhancer.setEnabled(false)', start: start);
        final leDisableStart = DateTime.now();
        try {
          await _loudnessEnhancer.setEnabled(false);
          _logInit(
            '_loudnessEnhancer.setEnabled(false) completed',
            start: leDisableStart,
          );
        } catch (e, st) {
          _logInitError(
            '_loudnessEnhancer.setEnabled(false) error',
            e,
            st,
            start: leDisableStart,
          );
        }

        _logInit('_loudnessEnhancer.setTargetGain(0.0)', start: start);
        final leZeroStart = DateTime.now();
        try {
          await _loudnessEnhancer.setTargetGain(0.0);
          _logInit(
            '_loudnessEnhancer.setTargetGain(0.0) completed',
            start: leZeroStart,
          );
        } catch (e, st) {
          _logInitError(
            '_loudnessEnhancer.setTargetGain(0.0) error',
            e,
            st,
            start: leZeroStart,
          );
        }
      }
    } on MissingPluginException catch (e, st) {
      _logInitError(
        'MissingPluginException in applyDspSettings',
        e,
        st,
        start: start,
      );
      // Non-Android / unit test environment
    } on UnimplementedError catch (e, st) {
      _logInitError(
        'UnimplementedError in applyDspSettings',
        e,
        st,
        start: start,
      );
      // Unsupported platform effect
    } catch (e, st) {
      _logInitError('Generic error in applyDspSettings', e, st, start: start);
      // Prevent DSP platform failures from interrupting audio playback
    }
    _logInit('applyDspSettings completed', start: start);
  }

  Future<void> setVolume(double volume) async {
    _userVolume = volume.clamp(0.0, 1.0);
    try {
      await _player.setVolume(_userVolume);
    } catch (_) {}
  }

  Future<void> setPlaylist(
    List<SongModel> songs,
    int initialIndex, {
    Duration? initialPosition,
    bool autoPlay = true,
  }) async {
    if (_isDisposed || songs.isEmpty) return;

    final validSongs = <SongModel>[];
    final sources = <AudioSource>[];

    for (final song in songs) {
      if (song.uri.trim().isEmpty) continue;
      final parsedUri = _resolveUri(song.uri);
      if (parsedUri == null) continue;

      if (parsedUri.scheme == 'file') {
        if (!File.fromUri(parsedUri).existsSync()) continue;
      }

      validSongs.add(song);
      sources.add(AudioSource.uri(parsedUri, tag: song));
    }

    if (sources.isEmpty) {
      _errorController.add(
        _isEnglish
            ? 'This audio file cannot be played. It may have been moved or deleted.'
            : 'فایل صوتی قابل پخش نیست. ممکن است حذف یا جابه‌جا شده باشد.',
      );
      return;
    }

    final targetSong = (initialIndex >= 0 && initialIndex < songs.length)
        ? songs[initialIndex]
        : songs.first;
    var mappedIndex = validSongs.indexWhere(
      (s) => s.audioId == targetSong.audioId,
    );
    if (mappedIndex < 0) mappedIndex = 0;

    _currentPlaylist = validSongs;
    _playlistStreamController.add(_currentPlaylist);

    try {
      await _audioSession?.setActive(true);
    } catch (_) {}

    try {
      final playlist = ConcatenatingAudioSource(
        useLazyPreparation: true,
        children: sources,
      );
      await _player.setAudioSource(
        playlist,
        initialIndex: mappedIndex,
        initialPosition: initialPosition ?? Duration.zero,
      );

      // DSP settings will be applied lazily when the player becomes ready
      // (see _setupLazyDspInitialization). We don't await it here to avoid
      // blocking on _equalizer.parameters before the audio session is active.

      await _audioHandler?.syncQueue(validSongs, mappedIndex);

      if (autoPlay) {
        await _player.play();
      }
    } catch (error) {
      _emitFriendlyError(error);
    }
  }

  Future<void> play() async {
    try {
      await _audioSession?.setActive(true);
    } catch (_) {}
    try {
      await _player.play();
    } catch (error) {
      _emitFriendlyError(error);
    }
  }

  Future<void> pause() async {
    try {
      await _player.pause();
    } catch (_) {}
  }

  Future<void> stopPlayerOnly() async {
    _clearSleepTimer();
    try {
      await _player.stop();
    } catch (_) {}
  }

  Future<void> stop() async {
    await stopPlayerOnly();
    try {
      await _audioHandler?.releasePlayback();
    } catch (_) {}
  }

  Future<void> seek(Duration position) async {
    try {
      await _player.seek(position);
    } catch (_) {}
  }

  Future<void> seekToNext() async {
    try {
      if (_player.hasNext) {
        await _player.seekToNext();
      } else if (_currentPlaylist.isNotEmpty) {
        await _player.seek(Duration.zero, index: 0);
      }
    } catch (error) {
      _emitFriendlyError(error);
    }
  }

  Future<void> seekToPrevious() async {
    try {
      if (_player.position.inSeconds > 3) {
        await _player.seek(Duration.zero);
      } else if (_player.hasPrevious) {
        await _player.seekToPrevious();
      } else if (_currentPlaylist.isNotEmpty) {
        await _player.seek(Duration.zero, index: _currentPlaylist.length - 1);
      }
    } catch (error) {
      _emitFriendlyError(error);
    }
  }

  Future<void> skipToIndex(int index) async {
    if (index < 0 || index >= _currentPlaylist.length) return;
    try {
      await _player.seek(Duration.zero, index: index);
      if (!_player.playing) {
        await _player.play();
      }
    } catch (error) {
      _emitFriendlyError(error);
    }
  }

  Future<void> setShuffleEnabled(bool enable) async {
    try {
      if (enable) {
        await _player.shuffle();
      }
      await _player.setShuffleModeEnabled(enable);
    } catch (_) {}
  }

  Future<void> toggleShuffle() async {
    await setShuffleEnabled(!_player.shuffleModeEnabled);
  }

  Future<void> setLoopMode(LoopMode mode) async {
    try {
      await _player.setLoopMode(mode);
    } catch (_) {}
  }

  Future<void> toggleLoopMode() async {
    switch (_player.loopMode) {
      case LoopMode.off:
        await setLoopMode(LoopMode.all);
        break;
      case LoopMode.all:
        await setLoopMode(LoopMode.one);
        break;
      case LoopMode.one:
        await setLoopMode(LoopMode.off);
        break;
    }
  }

  void setSleepTimer(int? minutes) {
    _clearSleepTimer();
    if (minutes != null && minutes > 0) {
      final duration = Duration(minutes: minutes);
      _sleepTargetTime = DateTime.now().add(duration);
      _sleepRemainingController.add(duration);

      _sleepTimer = Timer(duration, () {
        pause();
        _clearSleepTimer();
      });

      _sleepTickTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        final target = _sleepTargetTime;
        if (target == null) return;
        final remaining = target.difference(DateTime.now());
        if (remaining.isNegative) {
          _clearSleepTimer();
        } else {
          _sleepRemainingController.add(remaining);
        }
      });
    } else {
      _sleepRemainingController.add(null);
    }
  }

  void _clearSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTickTimer?.cancel();
    _sleepTickTimer = null;
    _sleepTargetTime = null;
    if (!_sleepRemainingController.isClosed) {
      _sleepRemainingController.add(null);
    }
  }

  Uri? _resolveUri(String rawUri) {
    try {
      final parsed = Uri.parse(rawUri);
      if (parsed.scheme.isEmpty) {
        return Uri.file(rawUri);
      }
      return parsed;
    } catch (_) {
      return null;
    }
  }

  void _emitFriendlyError(Object error) {
    if (_errorController.isClosed) return;
    if (error is PlayerException) {
      _errorController.add(
        _isEnglish
            ? 'Unable to play this file. It may be corrupted or unsupported.'
            : 'امکان پخش این فایل وجود ندارد. ممکن است فرمت پشتیبانی نشود یا فایل آسیب دیده باشد.',
      );
    } else {
      _errorController.add(
        _isEnglish
            ? 'Could not play this audio track. Please try another song.'
            : 'خطا در پخش فایل صوتی. لطفاً فایل دیگری را امتحان کنید.',
      );
    }
  }

  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    _clearSleepTimer();
    await _noisySub?.cancel();
    await _interruptionSub?.cancel();
    await _playbackErrorSub?.cancel();
    await _playerStateSub?.cancel();
    await _audioHandler?.disposeHandler();
    await _player.dispose();
    await _sleepRemainingController.close();
    await _errorController.close();
    await _playlistStreamController.close();
  }
}

class SpotyFaAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  final AudioPlayerService service;
  final Map<int, Uri?> _artworkUriCache = {};

  static const int _maxMediaSessionQueueSize = 120;

  StreamSubscription<PlaybackEvent>? _eventSub;
  StreamSubscription<int?>? _indexSub;
  StreamSubscription<Duration?>? _durationSub;
  StreamSubscription<bool>? _shuffleSub;
  StreamSubscription<LoopMode>? _loopSub;

  SpotyFaAudioHandler({required this.service}) {
    final player = service.player;

    _eventSub = player.playbackEventStream.listen(_broadcastState);
    _indexSub = player.currentIndexStream.listen((index) {
      if (index == null) return;
      final playlist = service.currentPlaylist;
      if (index >= 0 && index < playlist.length) {
        final queuePos = queue.value.indexWhere(
          (item) => (item.extras?['playlistIndex'] as int?) == index,
        );
        if (queuePos >= 0) {
          mediaItem.add(queue.value[queuePos]);
          _ensureArtworkForIndex(queuePos);
        } else {
          syncQueue(playlist, index);
        }
      }
    });
    _durationSub = player.durationStream.listen((dur) {
      final current = mediaItem.value;
      if (current != null && dur != null && current.duration != dur) {
        mediaItem.add(current.copyWith(duration: dur));
      }
    });
    _shuffleSub = player.shuffleModeEnabledStream.listen((_) {
      _broadcastState(player.playbackEvent);
    });
    _loopSub = player.loopModeStream.listen((_) {
      _broadcastState(player.playbackEvent);
    });
  }

  /// Synchronizes a bounded window around [currentIndex] to Android MediaSession
  /// to avoid Binder TransactionTooLargeException on huge offline libraries.
  Future<void> syncQueue(List<SongModel> songs, int currentIndex) async {
    if (songs.isEmpty) {
      queue.add(const []);
      return;
    }

    int start = 0;
    int end = songs.length;
    if (songs.length > _maxMediaSessionQueueSize) {
      const half = _maxMediaSessionQueueSize ~/ 2;
      start = (currentIndex - half).clamp(
        0,
        songs.length - _maxMediaSessionQueueSize,
      );
      end = (start + _maxMediaSessionQueueSize).clamp(0, songs.length);
    }

    final items = <MediaItem>[];
    for (var i = start; i < end; i++) {
      final song = songs[i];
      items.add(
        MediaItem(
          id: song.audioId.toString(),
          title: song.title,
          artist: song.artist,
          album: song.album,
          duration: song.duration > 0
              ? Duration(milliseconds: song.duration)
              : null,
          artUri: _artworkUriCache[song.audioId],
          extras: {
            'audioId': song.audioId,
            'uri': song.uri,
            'playlistIndex': i,
          },
        ),
      );
    }
    queue.add(items);

    final mappedCurrent = (currentIndex - start).clamp(0, items.length - 1);
    if (items.isNotEmpty) {
      mediaItem.add(items[mappedCurrent]);
      await _ensureArtworkForIndex(mappedCurrent);
    }
  }

  Future<void> _ensureArtworkForIndex(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    final item = queue.value[index];
    final audioId = item.extras?['audioId'] as int?;
    final songUri = item.extras?['uri'] as String?;
    if (audioId == null) return;

    if (_artworkUriCache.containsKey(audioId)) {
      final cachedUri = _artworkUriCache[audioId];
      if (cachedUri == null || File.fromUri(cachedUri).existsSync()) {
        if (cachedUri != null && item.artUri != cachedUri) {
          final updated = item.copyWith(artUri: cachedUri);
          final updatedQueue = List<MediaItem>.from(queue.value);
          updatedQueue[index] = updated;
          queue.add(updatedQueue);
          if (mediaItem.value?.id == updated.id) {
            mediaItem.add(updated);
          }
        }
        return;
      }
      _artworkUriCache.remove(audioId);
    }

    try {
      final uri = await ArtworkCache.getArtworkFileUri(
        audioId,
        uri: songUri,
        title: item.title,
        artist: item.artist,
        quality: ArtworkQuality.highRes,
      );
      _artworkUriCache[audioId] = uri;
      if (uri == null) return;

      if (index < queue.value.length && queue.value[index].id == item.id) {
        final updated = queue.value[index].copyWith(artUri: uri);
        final updatedQueue = List<MediaItem>.from(queue.value);
        updatedQueue[index] = updated;
        queue.add(updatedQueue);
        if (mediaItem.value?.id == updated.id) {
          mediaItem.add(updated);
        }
      }
    } catch (_) {
      _artworkUriCache[audioId] = null;
    }
  }

  void _broadcastState(PlaybackEvent event) {
    final player = service.player;
    final playing = player.playing;
    final activeIndex = event.currentIndex;
    final mappedQueueIndex = activeIndex == null
        ? null
        : queue.value.indexWhere(
            (item) => (item.extras?['playlistIndex'] as int?) == activeIndex,
          );

    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
          MediaAction.skipToPrevious,
          MediaAction.skipToNext,
          MediaAction.stop,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[player.processingState]!,
        playing: playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
        queueIndex: (mappedQueueIndex != null && mappedQueueIndex >= 0)
            ? mappedQueueIndex
            : null,
        shuffleMode: player.shuffleModeEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (player.loopMode) {
          LoopMode.off => AudioServiceRepeatMode.none,
          LoopMode.one => AudioServiceRepeatMode.one,
          LoopMode.all => AudioServiceRepeatMode.all,
        },
      ),
    );
  }

  Future<void> releasePlayback() async {
    await super.stop();
  }

  @override
  Future<void> play() => service.play();

  @override
  Future<void> pause() => service.pause();

  @override
  Future<void> stop() async {
    await service.stopPlayerOnly();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => service.seek(position);

  @override
  Future<void> skipToNext() => service.seekToNext();

  @override
  Future<void> skipToPrevious() => service.seekToPrevious();

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= queue.value.length) return;
    final playlistIdx =
        queue.value[index].extras?['playlistIndex'] as int? ?? index;
    await service.skipToIndex(playlistIdx);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    await service.setShuffleEnabled(
      shuffleMode != AudioServiceShuffleMode.none,
    );
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final mode = switch (repeatMode) {
      AudioServiceRepeatMode.none => LoopMode.off,
      AudioServiceRepeatMode.one => LoopMode.one,
      AudioServiceRepeatMode.all ||
      AudioServiceRepeatMode.group => LoopMode.all,
    };
    await service.setLoopMode(mode);
  }

  @override
  Future<void> onTaskRemoved() async {
    if (!service.player.playing) {
      await stop();
    }
  }

  Future<void> disposeHandler() async {
    await _eventSub?.cancel();
    await _indexSub?.cancel();
    await _durationSub?.cancel();
    await _shuffleSub?.cancel();
    await _loopSub?.cancel();
  }
}
