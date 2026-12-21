import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:just_audio/just_audio.dart';

/// Minimal player contract shared by the Android just_audio implementation and
/// the Windows desktop implementation. It intentionally mirrors only the
/// members used by AudioPlayerService, PlayerNotifier and the audio handler.
abstract class SpotyFaAudioPlayer {
  Stream<PlayerState> get playerStateStream;
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<bool> get shuffleModeEnabledStream;
  Stream<LoopMode> get loopModeStream;
  Stream<int?> get currentIndexStream;
  Stream<PlaybackEvent> get playbackEventStream;
  Stream<int?> get androidAudioSessionIdStream;

  PlayerState get playerState;
  PlaybackEvent get playbackEvent;
  ProcessingState get processingState;
  Duration get position;
  Duration? get duration;
  Duration get bufferedPosition;
  double get speed;
  double get volume;
  bool get playing;
  LoopMode get loopMode;
  bool get shuffleModeEnabled;
  int? get currentIndex;
  int? get nextIndex;
  int? get previousIndex;
  bool get hasNext;
  bool get hasPrevious;
  int? get androidAudioSessionId;
  Object? get currentSourceTag;

  Future<void> setVolume(double volume);
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position, {int? index});
  Future<void> seekToNext();
  Future<void> seekToPrevious();
  Future<void> setShuffleModeEnabled(bool enabled);
  Future<void> setLoopMode(LoopMode mode);
  Future<void> shuffle();
  Future<void> removePlaylistItem(int index);
  Future<void> addAudioSource(AudioSource audioSource);
  Future<void> dispose();
}

/// Android/just_audio delegate that preserves the existing Android playback
/// path exactly.
class JustAudioPlayerAdapter implements SpotyFaAudioPlayer {
  final AudioPlayer _inner;

  JustAudioPlayerAdapter(this._inner);

  @override
  Stream<PlayerState> get playerStateStream => _inner.playerStateStream;

  @override
  Stream<Duration> get positionStream => _inner.positionStream;

  @override
  Stream<Duration?> get durationStream => _inner.durationStream;

  @override
  Stream<bool> get shuffleModeEnabledStream =>
      _inner.shuffleModeEnabledStream;

  @override
  Stream<LoopMode> get loopModeStream => _inner.loopModeStream;

  @override
  Stream<int?> get currentIndexStream => _inner.currentIndexStream;

  @override
  Stream<PlaybackEvent> get playbackEventStream =>
      _inner.playbackEventStream;

  @override
  Stream<int?> get androidAudioSessionIdStream =>
      _inner.androidAudioSessionIdStream;

  @override
  PlayerState get playerState => _inner.playerState;

  @override
  PlaybackEvent get playbackEvent => _inner.playbackEvent;

  @override
  ProcessingState get processingState => _inner.processingState;

  @override
  Duration get position => _inner.position;

  @override
  Duration? get duration => _inner.duration;

  @override
  Duration get bufferedPosition => _inner.bufferedPosition;

  @override
  double get speed => _inner.speed;

  @override
  double get volume => _inner.volume;

  @override
  bool get playing => _inner.playing;

  @override
  LoopMode get loopMode => _inner.loopMode;

  @override
  bool get shuffleModeEnabled => _inner.shuffleModeEnabled;

  @override
  int? get currentIndex => _inner.currentIndex;

  @override
  int? get nextIndex => _inner.nextIndex;

  @override
  int? get previousIndex => _inner.previousIndex;

  @override
  bool get hasNext => _inner.hasNext;

  @override
  bool get hasPrevious => _inner.hasPrevious;

  @override
  int? get androidAudioSessionId => _inner.androidAudioSessionId;

  @override
  Object? get currentSourceTag => _inner.sequenceState.currentSource?.tag;

  @override
  Future<void> setVolume(double volume) => _inner.setVolume(volume);

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) {
    return _inner.setAudioSource(
      audioSource,
      preload: preload,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
  }

  @override
  Future<void> play() => _inner.play();

  @override
  Future<void> pause() => _inner.pause();

  @override
  Future<void> stop() => _inner.stop();

  @override
  Future<void> seek(Duration position, {int? index}) =>
      _inner.seek(position, index: index);

  @override
  Future<void> seekToNext() => _inner.seekToNext();

  @override
  Future<void> seekToPrevious() => _inner.seekToPrevious();

  @override
  Future<void> setShuffleModeEnabled(bool enabled) =>
      _inner.setShuffleModeEnabled(enabled);

  @override
  Future<void> setLoopMode(LoopMode mode) => _inner.setLoopMode(mode);

  @override
  Future<void> shuffle() => _inner.shuffle();

  @override
  Future<void> removePlaylistItem(int index) async {}

  @override
  Future<void> addAudioSource(AudioSource audioSource) async {}

  @override
  Future<void> dispose() => _inner.dispose();
}

// ---------------------------------------------------------------------------
// Windows desktop player (winmm / MCI)
// ---------------------------------------------------------------------------

typedef _MciSendStringNative =
    Uint32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32, IntPtr);
typedef _MciSendStringDart =
    int Function(Pointer<Utf16>, Pointer<Utf16>, int, int);
typedef _MciGetErrorStringNative =
    Uint32 Function(Uint32, Pointer<Utf16>, Uint32);
typedef _MciGetErrorStringDart =
    int Function(int, Pointer<Utf16>, int);

class _MciBindings {
  static final _MciBindings instance = _MciBindings._();

  late final DynamicLibrary _library = DynamicLibrary.open('winmm.dll');
  late final _MciSendStringDart sendString = _library
      .lookupFunction<_MciSendStringNative, _MciSendStringDart>(
        'mciSendStringW',
      );
  late final _MciGetErrorStringDart getErrorString = _library
      .lookupFunction<_MciGetErrorStringNative, _MciGetErrorStringDart>(
        'mciGetErrorStringW',
      );

  _MciBindings._();
}

class _WindowsTrack {
  final String path;
  final Object? tag;

  const _WindowsTrack({required this.path, required this.tag});
}

/// Windows local audio player backed by the built-in MCI / winmm subsystem.
///
/// This avoids adding native plugin binaries that are not present in the
/// project while still providing real local playback, seeking, volume, queue,
/// shuffle, repeat and position updates on Windows. MCI reliably supports
/// local MP3 and WAV playback with the default Windows codecs.
class WindowsMciAudioPlayer implements SpotyFaAudioPlayer {
  static const String _alias = 'spotyfa_desktop_player';

  final StreamController<PlayerState> _playerStateController =
      StreamController<PlayerState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationController =
      StreamController<Duration?>.broadcast();
  final StreamController<bool> _shuffleController =
      StreamController<bool>.broadcast();
  final StreamController<LoopMode> _loopModeController =
      StreamController<LoopMode>.broadcast();
  final StreamController<int?> _indexController =
      StreamController<int?>.broadcast();
  final StreamController<PlaybackEvent> _eventController =
      StreamController<PlaybackEvent>.broadcast();

  final List<_WindowsTrack> _tracks = [];
  final List<int> _shuffleOrder = [];

  Timer? _pollTimer;
  bool _disposed = false;
  bool _isOpen = false;
  bool _playing = false;
  bool _shuffleModeEnabled = false;
  LoopMode _loopMode = LoopMode.off;
  ProcessingState _processingState = ProcessingState.idle;
  int? _currentIndex;
  Duration _position = Duration.zero;
  Duration? _duration;
  double _volume = 1.0;
  DateTime _playStartedAt = DateTime.now();
  PlaybackEvent _lastEvent = PlaybackEvent(
    processingState: ProcessingState.idle,
  );

  WindowsMciAudioPlayer() {
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _pollPlayback(),
    );
  }

  bool _send(String command) {
    if (_disposed) return false;
    return using((Arena arena) {
      final commandPtr = command.toNativeUtf16(allocator: arena);
      final error = _MciBindings.instance.sendString(
        commandPtr,
        nullptr,
        0,
        0,
      );
      return error == 0;
    });
  }

  String _query(String command) {
    if (_disposed) return '';
    return using((Arena arena) {
      final commandPtr = command.toNativeUtf16(allocator: arena);
      final buffer = arena<Uint16>(512).cast<Utf16>();
      final error = _MciBindings.instance.sendString(
        commandPtr,
        buffer,
        511,
        0,
      );
      if (error != 0) return '';
      return buffer.toDartString().trim();
    });
  }

  String _errorText(int error) {
    if (error == 0) return '';
    return using((Arena arena) {
      final buffer = arena<Uint16>(256).cast<Utf16>();
      _MciBindings.instance.getErrorString(error, buffer, 255);
      final text = buffer.toDartString().trim();
      return text.isEmpty ? 'MCI error $error' : text;
    });
  }

  void _closeCurrent() {
    if (_isOpen) {
      _send('stop $_alias');
      _send('close $_alias');
    }
    _isOpen = false;
  }

  String _filePathForUri(Uri uri) {
    if (uri.scheme == 'file') return uri.toFilePath();
    if (uri.scheme.isEmpty) return uri.toString();
    return uri.toFilePath();
  }

  bool _openIndex(int index, {Duration position = Duration.zero}) {
    if (index < 0 || index >= _tracks.length) return false;
    final track = _tracks[index];
    final file = File(track.path);
    if (!file.existsSync()) return false;

    _closeCurrent();
    final safePath = track.path.replaceAll('"', '');
    final extension = track.path.toLowerCase();
    final types = extension.endsWith('.wav')
        ? const ['waveaudio', 'mpegvideo']
        : const ['mpegvideo', 'waveaudio'];
    var opened = false;
    for (final type in types) {
      if (_send('open "$safePath" type $type alias $_alias')) {
        opened = true;
        break;
      }
    }
    if (!opened && _send('open "$safePath" alias $_alias')) {
      opened = true;
    }
    if (!opened) return false;

    _isOpen = true;
    _send('set $_alias time format milliseconds');
    _send('setaudio $_alias volume to ${(_volume * 1000).round()}');
    final lengthText = _query('status $_alias length');
    final lengthMs = int.tryParse(lengthText) ?? 0;
    _duration = lengthMs > 0 ? Duration(milliseconds: lengthMs) : null;
    _currentIndex = index;
    _position = position;
    if (position > Duration.zero) {
      _send('seek $_alias to ${position.inMilliseconds}');
    }
    return true;
  }

  void _emitState() {
    if (_playerStateController.isClosed) return;
    _playerStateController.add(PlayerState(_playing, _processingState));
  }

  void _emitEvent() {
    if (_eventController.isClosed) return;
    _lastEvent = PlaybackEvent(
      processingState: _processingState,
      updatePosition: _position,
      bufferedPosition: _position,
      duration: _duration,
      currentIndex: _currentIndex,
    );
    _eventController.add(_lastEvent);
  }

  void _emitPosition() {
    if (_positionController.isClosed) return;
    _positionController.add(_position);
  }

  void _emitIndex() {
    if (_indexController.isClosed) return;
    _indexController.add(_currentIndex);
  }

  void _emitDuration() {
    if (_durationController.isClosed) return;
    _durationController.add(_duration);
  }

  bool _startPlayback() {
    if (!_isOpen) return false;
    if (!_send('play $_alias')) {
      _playing = false;
      _processingState = ProcessingState.idle;
      _emitState();
      _emitEvent();
      return false;
    }
    _playing = true;
    _processingState = ProcessingState.ready;
    _playStartedAt = DateTime.now();
    _emitState();
    _emitEvent();
    return true;
  }

  void _handleTrackCompleted() {
    if (_loopMode == LoopMode.one) {
      _send('seek $_alias to 0');
      _position = Duration.zero;
      _emitPosition();
      _startPlayback();
      return;
    }
    final next = nextIndex;
    if (next != null) {
      if (_openIndex(next)) {
        _emitDuration();
        _emitIndex();
        _startPlayback();
      } else {
        _playing = false;
        _processingState = ProcessingState.completed;
        _emitState();
        _emitEvent();
      }
      return;
    }
    if (_loopMode == LoopMode.all && _tracks.isNotEmpty) {
      final wrap = _shuffleModeEnabled && _shuffleOrder.isNotEmpty
          ? _shuffleOrder.first
          : 0;
      if (_openIndex(wrap)) {
        _emitDuration();
        _emitIndex();
        _startPlayback();
        return;
      }
    }
    _send('pause $_alias');
    _playing = false;
    _processingState = ProcessingState.completed;
    _position = _duration ?? _position;
    _emitPosition();
    _emitState();
    _emitEvent();
  }

  void _pollPlayback() {
    if (_disposed || !_isOpen || !_playing) return;
    final mode = _query('status $_alias mode').toLowerCase();
    final positionText = _query('status $_alias position');
    final positionMs = int.tryParse(positionText);
    if (positionMs != null) {
      _position = Duration(milliseconds: max(0, positionMs));
      final duration = _duration;
      if (duration != null && _position > duration) {
        _position = duration;
      }
    }
    final elapsed = DateTime.now().difference(_playStartedAt);
    if (elapsed > const Duration(milliseconds: 450)) {
      final duration = _duration;
      final reachedEnd =
          duration != null &&
          duration > Duration.zero &&
          _position >= duration - const Duration(milliseconds: 160);
      final stopped = mode == 'stopped' || mode == 'not ready';
      if (reachedEnd || (stopped && elapsed > const Duration(seconds: 1))) {
        _handleTrackCompleted();
        return;
      }
    }
    _emitPosition();
    _emitEvent();
  }

  Stream<T> _withInitial<T>(Stream<T> source, T Function() current) async* {
    yield current();
    yield* source;
  }

  @override
  Stream<PlayerState> get playerStateStream =>
      _withInitial(_playerStateController.stream, () => playerState);

  @override
  Stream<Duration> get positionStream =>
      _withInitial(_positionController.stream, () => _position);

  @override
  Stream<Duration?> get durationStream =>
      _withInitial(_durationController.stream, () => _duration);

  @override
  Stream<bool> get shuffleModeEnabledStream =>
      _withInitial(_shuffleController.stream, () => _shuffleModeEnabled);

  @override
  Stream<LoopMode> get loopModeStream =>
      _withInitial(_loopModeController.stream, () => _loopMode);

  @override
  Stream<int?> get currentIndexStream => _indexController.stream;

  @override
  Stream<PlaybackEvent> get playbackEventStream => _eventController.stream;

  @override
  Stream<int?> get androidAudioSessionIdStream => const Stream<int?>.empty();

  @override
  PlayerState get playerState => PlayerState(_playing, _processingState);

  @override
  PlaybackEvent get playbackEvent => _lastEvent;

  @override
  ProcessingState get processingState => _processingState;

  @override
  Duration get position => _position;

  @override
  Duration? get duration => _duration;

  @override
  Duration get bufferedPosition => _position;

  @override
  double get speed => 1.0;

  @override
  double get volume => _volume;

  @override
  bool get playing => _playing;

  @override
  LoopMode get loopMode => _loopMode;

  @override
  bool get shuffleModeEnabled => _shuffleModeEnabled;

  @override
  int? get currentIndex => _currentIndex;

  int? _sequencePositionFor(int index) {
    if (_tracks.isEmpty) return null;
    if (!_shuffleModeEnabled || _shuffleOrder.length != _tracks.length) {
      return index >= 0 && index < _tracks.length ? index : null;
    }
    final pos = _shuffleOrder.indexOf(index);
    return pos < 0 ? null : pos;
  }

  @override
  int? get nextIndex {
    final current = _currentIndex;
    if (current == null || _tracks.isEmpty) return null;
    final pos = _sequencePositionFor(current);
    if (pos == null) return null;
    if (_shuffleModeEnabled && _shuffleOrder.length == _tracks.length) {
      if (pos + 1 >= _shuffleOrder.length) return null;
      return _shuffleOrder[pos + 1];
    }
    return pos + 1 < _tracks.length ? pos + 1 : null;
  }

  @override
  int? get previousIndex {
    final current = _currentIndex;
    if (current == null || _tracks.isEmpty) return null;
    final pos = _sequencePositionFor(current);
    if (pos == null) return null;
    if (_shuffleModeEnabled && _shuffleOrder.length == _tracks.length) {
      if (pos <= 0) return null;
      return _shuffleOrder[pos - 1];
    }
    return pos > 0 ? pos - 1 : null;
  }

  @override
  bool get hasNext => nextIndex != null;

  @override
  bool get hasPrevious => previousIndex != null;

  @override
  int? get androidAudioSessionId => null;

  @override
  Object? get currentSourceTag {
    final index = _currentIndex;
    if (index == null || index < 0 || index >= _tracks.length) return null;
    return _tracks[index].tag;
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0).toDouble();
    if (_isOpen) {
      _send('setaudio $_alias volume to ${(_volume * 1000).round()}');
    }
  }

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    _closeCurrent();
    _tracks.clear();
    _shuffleOrder.clear();
    _playing = false;
    _position = initialPosition ?? Duration.zero;
    _duration = null;
    _currentIndex = null;
    _processingState = ProcessingState.loading;

    final sources = audioSource is ConcatenatingAudioSource
        ? audioSource.children
        : <AudioSource>[audioSource];
    for (final source in sources) {
      if (source is UriAudioSource) {
        final path = _filePathForUri(source.uri);
        _tracks.add(_WindowsTrack(path: path, tag: source.tag));
      }
    }
    _shuffleOrder.addAll(List<int>.generate(_tracks.length, (i) => i));
    _emitState();
    _emitDuration();
    if (_tracks.isEmpty) {
      _processingState = ProcessingState.idle;
      _emitState();
      return null;
    }

    final targetIndex = (initialIndex ?? 0).clamp(0, _tracks.length - 1);
    final opened = _openIndex(
      targetIndex,
      position: initialPosition ?? Duration.zero,
    );
    if (!opened) {
      _currentIndex = targetIndex;
      _processingState = ProcessingState.idle;
      _emitIndex();
      _emitState();
      _emitEvent();
      throw PlayerException(
        0,
        'Unable to open audio file on Windows: ${_tracks[targetIndex].path}',
        targetIndex,
      );
    }
    _processingState = ProcessingState.ready;
    _emitDuration();
    _emitIndex();
    _emitPosition();
    _emitState();
    _emitEvent();
    return _duration;
  }

  @override
  Future<void> play() async {
    if (_tracks.isEmpty || _currentIndex == null) return;
    if (_processingState == ProcessingState.completed) {
      await seek(Duration.zero);
    }
    if (!_isOpen) {
      if (!_openIndex(_currentIndex!, position: _position)) {
        throw PlayerException(
          0,
          'Unable to open audio file on Windows: ${_tracks[_currentIndex!].path}',
          _currentIndex,
        );
      }
      _processingState = ProcessingState.ready;
    }
    if (!_startPlayback()) {
      throw PlayerException(0, 'Windows audio playback could not start.', null);
    }
  }

  @override
  Future<void> pause() async {
    if (!_isOpen) {
      _playing = false;
      _emitState();
      return;
    }
    _send('pause $_alias');
    final positionText = _query('status $_alias position');
    final positionMs = int.tryParse(positionText);
    if (positionMs != null) {
      _position = Duration(milliseconds: max(0, positionMs));
    }
    _playing = false;
    _emitPosition();
    _emitState();
    _emitEvent();
  }

  @override
  Future<void> stop() async {
    if (_isOpen) {
      _send('stop $_alias');
    }
    _playing = false;
    _position = Duration.zero;
    _processingState = ProcessingState.idle;
    _emitPosition();
    _emitState();
    _emitEvent();
  }

  @override
  Future<void> seek(Duration position, {int? index}) async {
    if (_tracks.isEmpty) return;
    final targetIndex = index ?? _currentIndex ?? 0;
    if (targetIndex < 0 || targetIndex >= _tracks.length) return;
    var targetPosition = position < Duration.zero ? Duration.zero : position;
    final duration = _duration;
    if (targetIndex == _currentIndex &&
        duration != null &&
        targetPosition > duration) {
      targetPosition = duration;
    }
    if (targetIndex != _currentIndex || !_isOpen) {
      final wasPlaying = _playing;
      if (!_openIndex(targetIndex, position: targetPosition)) return;
      _processingState = ProcessingState.ready;
      _emitDuration();
      _emitIndex();
      _emitPosition();
      if (wasPlaying) {
        _startPlayback();
      } else {
        _emitState();
        _emitEvent();
      }
      return;
    }
    _send('seek $_alias to ${targetPosition.inMilliseconds}');
    _position = targetPosition;
    if (_processingState == ProcessingState.completed) {
      _processingState = ProcessingState.ready;
    }
    _emitPosition();
    _emitState();
    _emitEvent();
    if (_playing) {
      _send('play $_alias');
      _playStartedAt = DateTime.now();
    }
  }

  @override
  Future<void> seekToNext() async {
    final index = nextIndex;
    if (index != null) {
      await seek(Duration.zero, index: index);
    }
  }

  @override
  Future<void> seekToPrevious() async {
    final index = previousIndex;
    if (index != null) {
      await seek(Duration.zero, index: index);
    }
  }

  @override
  Future<void> setShuffleModeEnabled(bool enabled) async {
    _shuffleModeEnabled = enabled;
    if (!_shuffleController.isClosed) {
      _shuffleController.add(enabled);
    }
    _emitEvent();
  }

  @override
  Future<void> setLoopMode(LoopMode mode) async {
    _loopMode = mode;
    if (!_loopModeController.isClosed) {
      _loopModeController.add(mode);
    }
    _emitEvent();
  }

  @override
  Future<void> shuffle() async {
    _shuffleOrder
      ..clear()
      ..addAll(List<int>.generate(_tracks.length, (i) => i));
    if (_shuffleOrder.length > 1) {
      _shuffleOrder.shuffle(Random());
      final current = _currentIndex;
      if (current != null) {
        _shuffleOrder.remove(current);
        final insertAt = Random().nextInt(_shuffleOrder.length + 1);
        _shuffleOrder.insert(insertAt, current);
      }
    }
  }

  @override
  Future<void> removePlaylistItem(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    final current = _currentIndex;
    final removedCurrent = current == index;
    _tracks.removeAt(index);
    _shuffleOrder.removeWhere((i) => i == index);
    for (var i = 0; i < _shuffleOrder.length; i++) {
      if (_shuffleOrder[i] > index) {
        _shuffleOrder[i] = _shuffleOrder[i] - 1;
      }
    }
    if (removedCurrent) {
      _closeCurrent();
      _playing = false;
      _currentIndex = _tracks.isEmpty
          ? null
          : index.clamp(0, _tracks.length - 1);
      _position = Duration.zero;
      _duration = null;
      _processingState = ProcessingState.idle;
      _emitDuration();
      _emitIndex();
      _emitPosition();
      _emitState();
      _emitEvent();
    } else if (current != null && current > index) {
      _currentIndex = current - 1;
      _emitIndex();
    }
  }

  @override
  Future<void> addAudioSource(AudioSource audioSource) async {
    if (audioSource is! UriAudioSource) return;
    final path = _filePathForUri(audioSource.uri);
    _tracks.add(_WindowsTrack(path: path, tag: audioSource.tag));
    _shuffleOrder.add(_tracks.length - 1);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _pollTimer?.cancel();
    _pollTimer = null;
    // Close the native MCI device before marking disposed so _send() still
    // issues the stop/close commands and releases the device handle.
    _closeCurrent();
    _disposed = true;
    await _playerStateController.close();
    await _positionController.close();
    await _durationController.close();
    await _shuffleController.close();
    await _loopModeController.close();
    await _indexController.close();
    await _eventController.close();
  }

  /// Returns the last MCI error text helper for diagnostics; not used in UI.
  String debugLastError(int error) => _errorText(error);
}
