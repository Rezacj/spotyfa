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

/// Creates the Android notification channel for media playback.
/// Must be called before AudioService.init() to ensure the channel exists.
Future<void> _ensureNotificationChannel() async {
  if (!Platform.isAndroid) return;
  
  const channelId = 'com.spotyfa.app.channel.audio';
  const channelName = 'SpotyFa Music Playback';
  const channelDescription = 'Background music playback and lock-screen controls';
  
  try {
    const MethodChannel channel = MethodChannel('com.spotyfa.app/notification');
    await channel.invokeMethod('createNotificationChannel', {
      'id': channelId,
      'name': channelName,
      'description': channelDescription,
      'importance': 3, // IMPORTANCE_LOW - media playback channels should be low priority
    });
    debugPrint('AUDIO_INIT_DEBUG: Notification channel created/verified');
  } on PlatformException catch (e) {
    debugPrint('AUDIO_INIT_DEBUG: Notification channel creation failed: ${e.message}');
  } catch (e) {
    debugPrint('AUDIO_INIT_DEBUG: Notification channel error: $e');
  }
}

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

/// Diagnostic helper for playback lifecycle tracing
void _logPlayback(String message, {DateTime? start}) {
  final elapsed = start != null
      ? DateTime.now().difference(start).inMilliseconds
      : 0;
  debugPrint('AUDIO_PLAYBACK_DEBUG: $message (${elapsed}ms)');
}

/// Diagnostic helper for initial volume trace
void _logInitialVolume(String message, {DateTime? start}) {
  final now = DateTime.now();
  final ts = now.millisecondsSinceEpoch % 1000000;
  final elapsed = start != null ? now.difference(start).inMilliseconds : 0;
  debugPrint('INITIAL_VOLUME_TRACE: $message [ts=${ts}ms elapsed=${elapsed}ms]');
}

/// Diagnostic helper for track selection synchronization trace
void _logTrackSelection(String message, {DateTime? start}) {
  final now = DateTime.now();
  final ts = now.millisecondsSinceEpoch % 1000000;
  final elapsed = start != null ? now.difference(start).inMilliseconds : 0;
  debugPrint('TRACK_SELECTION_TRACE: $message [ts=${ts}ms elapsed=${elapsed}ms]');
}

/// Diagnostic helper for playback race trace
void _logPlaybackRace(String message, {DateTime? start}) {
  final now = DateTime.now();
  final ts = now.millisecondsSinceEpoch % 1000000;
  final elapsed = start != null ? now.difference(start).inMilliseconds : 0;
  debugPrint('PLAYBACK_RACE_TRACE: $message [ts=${ts}ms elapsed=${elapsed}ms]');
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

  /// Completes once the correct volume has been applied to the active native
  /// player. All paths that can start playback must await this completer to
  /// ensure no audio sample is heard before the correct volume is in place.
  Completer<void>? _volumeReadyCompleter;

  /// Monotonic token for the most recent user playlist selection/install.
  int _playlistInstallToken = 0;

  /// True only after the active playlist load has completed and the native
  /// player has been positioned at the requested initial index.
  bool _playlistInstalled = false;

  /// True when a transient pre-seek index event (ExoPlayer reports index 0
  /// before applying the requested initial index) may still arrive.
  bool _awaitingInitialIndex = false;
  int? _expectedInitialIndex;

  /// Deduplicates one-time DSP initialization across ready/session triggers.
  Future<void>? _dspInitFuture;

  StreamSubscription<int?>? _androidSessionSub;
  StreamSubscription<PlayerState>? _playerStateSub;

  AudioPlayerService() {
    _player = AudioPlayer(
      audioPipeline: AudioPipeline(
        androidAudioEffects: [_equalizer, _loudnessEnhancer],
      ),
    );
    // Set volume to 0 immediately to prevent any audio output at full volume
    // before restorePreferences() applies the user's saved volume.
    // This is a critical guard against startup volume spikes.
    unawaited(_player.setVolume(0.0));
    // Volume ready completer starts incomplete; it will be completed in
    // _ensureVolumeReady() after the native platform is active and volume
    // has been set to _userVolume.
    _volumeReadyCompleter = Completer<void>();

    // Native AudioEffects (Equalizer/LoudnessEnhancer) are created and
    // destroyed whenever ExoPlayer's audio session ID changes. just_audio's
    // native setAudioSessionId() clears and recreates effects from the
    // InitRequest snapshot (enabled/targetGain captured at platform
    // activation), so re-apply the latest DSP settings against the live
    // session whenever it becomes available or changes.
    _androidSessionSub = _player.androidAudioSessionIdStream.listen((sessionId) {
      _logInitialVolume(
        'androidAudioSessionId changed -> $sessionId '
        '(native effects recreated) playerVol=${_player.volume}',
      );
      if (sessionId == null) return;
      final inFlight = _dspInitFuture;
      if (inFlight != null) {
        // Re-apply once the in-flight initialization completes so effects
        // recreated for this session end up with the computed gains.
        unawaited(
          inFlight.whenComplete(() {
            if (_latestSettings != null &&
                _player.androidAudioSessionId == sessionId) {
              unawaited(applyDspSettings(_latestSettings!));
            }
          }),
        );
      } else if (_dspInitialized && _latestSettings != null) {
        unawaited(applyDspSettings(_latestSettings!));
      } else if (_pendingDspSettings != null) {
        unawaited(_ensureDspInitialized());
      }
    });
  }

  AudioPlayer get player => _player;
  List<SongModel> get currentPlaylist => _currentPlaylist;

  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<bool> get shuffleModeEnabledStream => _player.shuffleModeEnabledStream;
  Stream<LoopMode> get loopModeStream => _player.loopModeStream;
  /// Verified playlist index stream. Native index events are only emitted
  /// after the active playlist has finished installing, and transient
  /// pre-seek events (e.g. index 0 before seeking to initialIndex 6) are
  /// suppressed so they cannot be applied against the newly selected playlist.
  Stream<int?> get currentIndexStream =>
      _player.currentIndexStream.where((index) {
        if (index == null) return false;
        return _acceptCurrentIndexEvent(index);
      });

  /// Whether the active playlist load has completed and its requested initial
  /// index has been installed. Native index events are only trustworthy while
  /// this is true.
  bool get isPlaylistInstalled => _playlistInstalled;

  /// Marks the start of a user-driven playlist selection. Called before the
  /// optimistic UI update so stale index events from the previous playlist are
  /// gated immediately, even before setPlaylist() starts executing.
  void beginPlaylistSelection() {
    _playlistInstallToken++;
    _playlistInstalled = false;
    _awaitingInitialIndex = false;
    _expectedInitialIndex = null;
    _logPlaybackRace(
      'beginPlaylistSelection token=$_playlistInstallToken — index events gated',
    );
  }

  /// Single validation gate used by both the service's exposed
  /// [currentIndexStream] and [SpotyFaAudioHandler]'s raw native listener.
  bool shouldPublishNativeIndex(int index) =>
      _acceptCurrentIndexEvent(index);

  bool _acceptCurrentIndexEvent(int index) {
    if (!_playlistInstalled) {
      _logTrackSelection(
        '[currentIndex] SUPPRESSED index=$index while playlist installing '
        '(token=$_playlistInstallToken requested=$_expectedInitialIndex)',
      );
      return false;
    }
    if (_awaitingInitialIndex) {
      if (index != _expectedInitialIndex) {
        _logTrackSelection(
          '[currentIndex] SUPPRESSED stale index=$index before initial index '
          'settled (expected=$_expectedInitialIndex token=$_playlistInstallToken)',
        );
        return false;
      }
      _awaitingInitialIndex = false;
      _logTrackSelection(
        '[currentIndex] CONFIRMED initial index=$index '
        '(token=$_playlistInstallToken)',
      );
    }
    return true;
  }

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
        _logInitialVolume('becomingNoisyEventStream -> pause()');
        pause();
      });

      _interruptionSub = _audioSession!.interruptionEventStream.listen((event) {
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _logInitialVolume('interruption duck -> setVolume(_userVolume * 0.3)');
              _player.setVolume((_userVolume * 0.3).clamp(0.0, 1.0));
              break;
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              _resumeAfterInterruption = _player.playing;
              _logInitialVolume('interruption pause/unknown -> pause() _resumeAfterInterruption=$_resumeAfterInterruption');
              pause();
              break;
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _logInitialVolume('interruption duck end -> setVolume(_userVolume)');
              _player.setVolume(_userVolume);
              break;
            case AudioInterruptionType.pause:
              if (_resumeAfterInterruption) {
                _resumeAfterInterruption = false;
                _logInitialVolume('interruption pause end -> play()');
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

    // Ensure notification channel exists before starting AudioService
    _logInit('Creating notification channel', start: initStart);
    await _ensureNotificationChannel();
    _logInit('Notification channel ready', start: initStart);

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
          androidNotificationIcon: 'mipmap/ic_stat_music_note',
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
      'restorePreferences: eqEnabled=${settings.eqEnabled}, bassEnabled=${settings.bassEnabled}, vocalClarityEnabled=${settings.vocalClarityEnabled}, playbackVolume=${settings.playbackVolume} _userVolume=$_userVolume playerVol=${_player.volume}',
      start: start,
    );

    _logInit('_player.setVolume BEFORE', start: start);
    final volStart = DateTime.now();
    try {
      await _player.setVolume(_userVolume);
      _logInit('_player.setVolume AFTER _userVolume=$_userVolume playerVol=${_player.volume}', start: volStart);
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

  /// Runs the one-time DSP initialization exactly once. All triggers (player
  /// ready, audio session available, pre-play checkpoint) share the same
  /// future so effects are never enabled by two overlapping initializations.
  Future<void> _ensureDspInitialized() {
    final existing = _dspInitFuture;
    if (existing != null) return existing;
    if (_dspInitialized) return Future.value();
    final settings = _latestSettings ?? _pendingDspSettings;
    if (settings == null) return Future.value();
    _pendingDspSettings = null;
    final future = applyDspSettings(settings).then((_) {
      _dspInitialized = true;
      _logInit('DSP initialization completed (dspInitialized=true)');
    }).catchError((Object e, StackTrace st) {
      _logInitError('DSP initialization failed', e, st);
    }).whenComplete(() {
      _dspInitFuture = null;
    });
    _dspInitFuture = future;
    return future;
  }

  /// Sets up listeners to initialize DSP when the player/session is active.
  void _setupLazyDspInitialization() {
    if (_playerStateSub != null) return; // Already set up

    // Check current state immediately in case player is already ready
    final currentState = _player.playerState;
    if (currentState.processingState == ProcessingState.ready &&
        !_dspInitialized &&
        (_pendingDspSettings != null || _latestSettings != null)) {
      _logInit('Player already ready — initializing DSP immediately');
      unawaited(_ensureDspInitialized());
    }

    _playerStateSub = _player.playerStateStream.listen(
      (state) {
        _logInitialVolume(
          'playerState processing=${state.processingState} playing=${state.playing} '
          'playerVol=${_player.volume} sessionId=${_player.androidAudioSessionId} '
          'eqEnabledDart=${_equalizer.enabled} leEnabledDart=${_loudnessEnhancer.enabled}',
        );
        if (state.processingState == ProcessingState.ready &&
            !_dspInitialized &&
            (_pendingDspSettings != null || _latestSettings != null)) {
          _logInit(
            'Player ready — ensuring DSP initialization '
            '(eqEnabledDart=${_equalizer.enabled})',
          );
          unawaited(_ensureDspInitialized());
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

        // Determine whether the computed curve requires the hardware
        // equalizer at all. A neutral curve must leave the device Equalizer
        // bypassed: enabling a fresh Equalizer activates the device's default
        // preset (e.g. Xiaomi/MIUI default bass boost) until band levels are
        // overwritten, which is audible as a loud-start-then-drop on the very
        // first playback after cold launch.
        final needsEqualizer = dsp.effectiveBandsDb.any(
          (gainDb) => gainDb.abs() > 0.01,
        );
        _logInitialVolume(
          'DSP apply: eqEnabledDart=${_equalizer.enabled} eqSettingsEnabled=${settings.eqEnabled} '
          'needsEqualizer=$needsEqualizer effectiveBandsDb=${dsp.effectiveBandsDb} '
          'compDb=${dsp.loudnessCompensationDb} '
          'sessionId=${_player.androidAudioSessionId} playerVol=${_player.volume}',
          start: start,
        );

        // Write band gains BEFORE enabling the Equalizer so the device
        // default preset is never the active curve when audio is audible.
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

        // Enable the hardware EQ last, and only for a non-neutral curve.
        if (!needsEqualizer) {
          if (_equalizer.enabled) {
            _logInitialVolume(
              'EQ bypass: disabling hardware Equalizer (neutral curve)',
              start: start,
            );
            try {
              await _equalizer.setEnabled(false);
              _logInitialVolume(
                'EQ bypass: _equalizer.setEnabled(false) completed',
                start: start,
              );
            } catch (e, st) {
              _logInitError(
                '_equalizer.setEnabled(false) error',
                e,
                st,
                start: start,
              );
            }
          } else {
            _logInitialVolume(
              'EQ bypass: hardware Equalizer stays disabled (neutral curve)',
              start: start,
            );
          }
        } else {
          _logInitialVolume(
            '_equalizer.setEnabled(true) AFTER band gains (set-before-enable)',
            start: start,
          );
          final eqEnableStart = DateTime.now();
          try {
            await _equalizer.setEnabled(true);
            _logInitialVolume(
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
        }

        final compDb = dsp.loudnessCompensationDb;
        _logInit('loudnessCompensationDb=$compDb', start: start);
        if (compDb > 0.05) {
          // Set target gain BEFORE enabling so the effect never enables at
          // its previous/default gain.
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
        } else {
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

        _logInitialVolume(
          'DSP disabled path complete: eqEnabledDart=${_equalizer.enabled} '
          'leEnabledDart=${_loudnessEnhancer.enabled} '
          'sessionId=${_player.androidAudioSessionId} playerVol=${_player.volume}',
          start: start,
        );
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

  /// Ensures the authoritative volume is applied to the native player before
  /// any audio can become audible. Called before play() and skipToIndex().
  Future<void> _ensureVolumeReady() async {
    // If we already completed, just wait for the existing completer.
    if (_volumeReadyCompleter == null) return;
    if (_volumeReadyCompleter!.isCompleted) return;
    
    _logInitialVolume('_ensureVolumeReady START _userVolume=$_userVolume playerVol=${_player.volume}');
    // Apply volume to the (now active) native platform
    await _player.setVolume(_userVolume);
    _logInitialVolume('_ensureVolumeReady AFTER setVolume _userVolume=$_userVolume playerVol=${_player.volume}');
    
    // Mark volume as ready
    _volumeReadyCompleter!.complete();
    _volumeReadyCompleter = null;
  }

  Future<void> setVolume(double volume) async {
    _logPlayback('[setVolume] START volume=$volume _userVolume=$_userVolume playerVol=${_player.volume}');
    _userVolume = volume.clamp(0.0, 1.0);
    try {
      await _player.setVolume(_userVolume);
      _logPlayback('[setVolume] AFTER setVolume _userVolume=$_userVolume playerVol=${_player.volume}');
    } catch (e) {
      _logPlayback('[setVolume] ERROR err=$e');
    }
  }

  Future<void> setPlaylist(
    List<SongModel> songs,
    int initialIndex, {
    Duration? initialPosition,
    bool autoPlay = true,
  }) async {
    if (_isDisposed || songs.isEmpty) return;

    // Generate a unique playback request ID for diagnostic tracing
    final requestId = DateTime.now().microsecondsSinceEpoch.toString().substring(8);

    // Invalidate any in-flight playlist load and gate native index events
    // until this playlist's load has completed and settled on its initialIndex.
    final installToken = ++_playlistInstallToken;
    _playlistInstalled = false;
    _awaitingInitialIndex = false;
    _expectedInitialIndex = null;

    // Reset volume readiness for the new playlist - a new completer will be
    // created and completed in _ensureVolumeReady after the native platform
    // is active and volume is applied.
    _volumeReadyCompleter = Completer<void>();

    _logPlayback('[setPlaylist] START requestId=$requestId token=$installToken autoPlay=$autoPlay initialIndex=$initialIndex songCount=${songs.length} _userVolume=$_userVolume', start: DateTime.now());
    _logPlaybackRace('[setPlaylist] START requestId=$requestId token=$installToken initialIndex=$initialIndex autoPlay=$autoPlay');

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
      _logPlayback('[setPlaylist] EMPTY SOURCES requestId=$requestId');
      return;
    }

    final targetSong = (initialIndex >= 0 && initialIndex < songs.length)
        ? songs[initialIndex]
        : songs.first;
    var mappedIndex = validSongs.indexWhere(
      (s) => s.audioId == targetSong.audioId,
    );
    if (mappedIndex < 0) mappedIndex = 0;

    _expectedInitialIndex = mappedIndex;
    _currentPlaylist = validSongs;
    _playlistStreamController.add(_currentPlaylist);

    try {
      _logPlayback('[setPlaylist] activating audio session requestId=$requestId');
      await _audioSession?.setActive(true);
      _logPlayback('[setPlaylist] audio session active requestId=$requestId');
      if (installToken != _playlistInstallToken) {
        _logPlaybackRace('[setPlaylist] SUPERSEDED after audio session requestId=$requestId token=$installToken latest=$_playlistInstallToken');
        return;
      }
    } catch (e) {
      _logPlayback('[setPlaylist] audio session error requestId=$requestId err=$e');
    }

    // CRITICAL: Apply user volume BEFORE setAudioSource to prevent any
    // audio output during source preparation at default volume (1.0).
    _logPlayback('[setPlaylist] BEFORE setVolume (pre-source) requestId=$requestId playerVol=${_player.volume} _userVolume=$_userVolume');
    await _player.setVolume(_userVolume);
    _logPlayback('[setPlaylist] AFTER setVolume (pre-source) requestId=$requestId playerVol=${_player.volume}');
    if (installToken != _playlistInstallToken) {
      _logPlaybackRace('[setPlaylist] SUPERSEDED after setVolume requestId=$requestId token=$installToken latest=$_playlistInstallToken');
      return;
    }

    try {
      _logPlayback('[setPlaylist] setting audio source requestId=$requestId mappedIndex=$mappedIndex');
      final playlist = ConcatenatingAudioSource(
        useLazyPreparation: true,
        children: sources,
      );
      await _player.setAudioSource(
        playlist,
        initialIndex: mappedIndex,
        initialPosition: initialPosition ?? Duration.zero,
      );
      if (installToken != _playlistInstallToken) {
        _logPlaybackRace('[setPlaylist] SUPERSEDED after setAudioSource requestId=$requestId token=$installToken latest=$_playlistInstallToken');
        return;
      }
      _logPlayback('[setPlaylist] audio source set requestId=$requestId playerVol=${_player.volume} processingState=${_player.processingState} playerIndex=${_player.currentIndex}');

      // The load is complete. Only now may native index events be trusted.
      // If the player has not yet reported the requested initial index, keep
      // filtering until it does so a late pre-seek index (0) cannot be applied
      // against the new playlist.
      _playlistInstalled = true;
      final settledIndex = _player.currentIndex;
      if (settledIndex == mappedIndex) {
        _awaitingInitialIndex = false;
        _expectedInitialIndex = null;
        _logTrackSelection('[setPlaylist] INSTALLED token=$installToken mappedIndex=$mappedIndex currentIndex=$settledIndex (confirmed)');
      } else {
        _awaitingInitialIndex = true;
        _logTrackSelection('[setPlaylist] INSTALLED token=$installToken mappedIndex=$mappedIndex currentIndex=$settledIndex (awaiting initial index confirmation)');
      }

      await _audioHandler?.syncQueue(validSongs, mappedIndex);
      if (installToken != _playlistInstallToken) {
        _logPlaybackRace('[setPlaylist] SUPERSEDED after syncQueue requestId=$requestId token=$installToken latest=$_playlistInstallToken');
        return;
      }

      if (autoPlay) {
        // If the native audio session already exists (effects live), finish
        // DSP setup before the first audible sample. With band-gains written
        // before enabling and neutral curves bypassing the Equalizer, even a
        // late DSP init cannot produce a transient default-preset spike.
        if (_player.androidAudioSessionId != null) {
          _logPlaybackRace('[setPlaylist] awaiting DSP init before play requestId=$requestId sessionId=${_player.androidAudioSessionId}');
          await _ensureDspInitialized();
          if (installToken != _playlistInstallToken) {
            _logPlaybackRace('[setPlaylist] SUPERSEDED after DSP init requestId=$requestId token=$installToken latest=$_playlistInstallToken');
            return;
          }
        }

        // Ensure volume is ready on the active native platform BEFORE play()
        _logPlayback('[setPlaylist] BEFORE _ensureVolumeReady requestId=$requestId');
        await _ensureVolumeReady();
        _logPlayback('[setPlaylist] AFTER _ensureVolumeReady requestId=$requestId');
        if (installToken != _playlistInstallToken) {
          _logPlaybackRace('[setPlaylist] SUPERSEDED before play requestId=$requestId token=$installToken latest=$_playlistInstallToken');
          return;
        }

        _logPlayback('[setPlaylist] calling play() requestId=$requestId');
        _logPlaybackRace('[setPlaylist] BEFORE play() requestId=$requestId sessionId=${_player.androidAudioSessionId} dspInitDone=$_dspInitialized playerVol=${_player.volume}');
        await _player.play();
        _logPlayback('[setPlaylist] play() returned requestId=$requestId playerVol=${_player.volume} playing=${_player.playing}');
      }
    } catch (error) {
      _logPlayback('[setPlaylist] ERROR requestId=$requestId err=$error');
      if (installToken == _playlistInstallToken) {
        _playlistInstalled = false;
        _awaitingInitialIndex = false;
      }
      _emitFriendlyError(error);
    }
    _logPlayback('[setPlaylist] END requestId=$requestId');
  }

  Future<void> play() async {
    _logPlayback('[play] START playerVol=${_player.volume} playing=${_player.playing} processingState=${_player.processingState} _userVolume=$_userVolume');
    try {
      await _audioSession?.setActive(true);
    } catch (_) {}
    // Ensure user volume is applied before playback starts to prevent
    // temporary full-volume playback.
    _logPlayback('[play] BEFORE _ensureVolumeReady playerVol=${_player.volume} _userVolume=$_userVolume');
    await _ensureVolumeReady();
    _logPlayback('[play] AFTER _ensureVolumeReady playerVol=${_player.volume}');
    try {
      await _player.play();
      _logPlayback('[play] play() returned playerVol=${_player.volume} playing=${_player.playing}');
    } catch (error) {
      _logPlayback('[play] ERROR err=$error');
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
        // Ensure user volume is applied before playback starts to prevent
        // temporary full-volume playback when skipping tracks.
        _logPlayback('[skipToIndex] BEFORE _ensureVolumeReady playerVol=${_player.volume} _userVolume=$_userVolume');
        await _ensureVolumeReady();
        _logPlayback('[skipToIndex] AFTER _ensureVolumeReady playerVol=${_player.volume}');
        await _player.play();
        _logPlayback('[skipToIndex] play() returned playerVol=${_player.volume} playing=${_player.playing}');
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
    await _androidSessionSub?.cancel();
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
      _logPlayback('[AudioHandler.currentIndexStream] index=$index queueSize=${queue.value.length}');
      if (!service.shouldPublishNativeIndex(index)) {
        _logTrackSelection(
          '[AudioHandler.currentIndexStream] GATED index=$index '
          '(installed=${service.isPlaylistInstalled} queueSize=${queue.value.length})',
        );
        return;
      }
      final playlist = service.currentPlaylist;
      if (index >= 0 && index < playlist.length) {
        final queuePos = queue.value.indexWhere(
          (item) => (item.extras?['playlistIndex'] as int?) == index,
        );
        if (queuePos >= 0) {
          _logPlayback('[AudioHandler] queuePos=$queuePos found, updating mediaItem');
          mediaItem.add(queue.value[queuePos]);
          _ensureArtworkForIndex(queuePos);
        } else {
          _logPlayback('[AudioHandler] queuePos not found, syncQueue');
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
    _logPlayback('[syncQueue] START songs=${songs.length} currentIndex=$currentIndex queueSize=${queue.value.length}');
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
      final cachedArtUri = _artworkUriCache[song.audioId];
      _logPlayback('[syncQueue] song[$i] audioId=${song.audioId} cachedArtUri=$cachedArtUri');
      items.add(
        MediaItem(
          id: song.audioId.toString(),
          title: song.title,
          artist: song.artist,
          album: song.album,
          duration: song.duration > 0
              ? Duration(milliseconds: song.duration)
              : null,
          artUri: cachedArtUri,
          extras: {
            'audioId': song.audioId,
            'uri': song.uri,
            'playlistIndex': i,
          },
        ),
      );
    }
    queue.add(items);
    _logPlayback('[syncQueue] queue.add(items) done items=${items.length}');

    final mappedCurrent = (currentIndex - start).clamp(0, items.length - 1);
    if (items.isNotEmpty) {
      // CRITICAL FIX: Pre-resolve artwork for the currently playing song
      // BEFORE publishing the MediaItem to MediaSession. This ensures Android
      // notification/lock-screen gets valid artwork immediately, not null.
      final currentSong = songs[currentIndex];
      _logPlayback('[syncQueue] pre-resolving artwork for current song audioId=${currentSong.audioId}');
      await _ensureArtworkForIndex(mappedCurrent);
      
      // Re-read the item from queue (may have been updated with artwork)
      final updatedItem = queue.value[mappedCurrent];
      _logPlayback('[syncQueue] mediaItem.add current=$mappedCurrent artUri=${updatedItem.artUri}');
      mediaItem.add(updatedItem);
    }
    _logPlayback('[syncQueue] END');
  }

  Future<void> _ensureArtworkForIndex(int index) async {
    _logPlayback('[_ensureArtworkForIndex] START index=$index queueSize=${queue.value.length}');
    if (index < 0 || index >= queue.value.length) return;
    final item = queue.value[index];
    final audioId = item.extras?['audioId'] as int?;
    final songUri = item.extras?['uri'] as String?;
    if (audioId == null) return;

    _logPlayback('[_ensureArtworkForIndex] audioId=$audioId songUri=$songUri currentArtUri=${item.artUri} cachedArtUri=${_artworkUriCache[audioId]}');

    if (_artworkUriCache.containsKey(audioId)) {
      final cachedUri = _artworkUriCache[audioId];
      // For content:// URIs (FileProvider), we can't check file existence directly.
      // Trust the cache if URI is not null, as ArtworkCache ensures file is written.
      if (cachedUri != null) {
        if (item.artUri != cachedUri) {
          _logPlayback('[_ensureArtworkForIndex] updating mediaItem with cached artUri=$cachedUri');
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
      _logPlayback('[_ensureArtworkForIndex] calling ArtworkCache.getArtworkFileUri');
      final uri = await ArtworkCache.getArtworkFileUri(
        audioId,
        uri: songUri,
        title: item.title,
        artist: item.artist,
        quality: ArtworkQuality.highRes,
      );
      _logPlayback('[_ensureArtworkForIndex] ArtworkCache returned uri=$uri');
      _artworkUriCache[audioId] = uri;
      if (uri == null) return;

      if (index < queue.value.length && queue.value[index].id == item.id) {
        _logPlayback('[_ensureArtworkForIndex] updating mediaItem with new artUri=$uri');
        final updated = queue.value[index].copyWith(artUri: uri);
        final updatedQueue = List<MediaItem>.from(queue.value);
        updatedQueue[index] = updated;
        queue.add(updatedQueue);
        if (mediaItem.value?.id == updated.id) {
          mediaItem.add(updated);
        }
      }
    } catch (e) {
      _logPlayback('[_ensureArtworkForIndex] ERROR e=$e');
      _artworkUriCache[audioId] = null;
    }
    _logPlayback('[_ensureArtworkForIndex] END');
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
