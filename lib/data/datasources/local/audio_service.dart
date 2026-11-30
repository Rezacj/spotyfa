import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

/// =============================================
/// 🎧 اتصال just_audio به audio_service
/// برای نوتیفیکیشن، قفل صفحه و کنترل‌های فیزیکی
/// =============================================
class SpotyFaAudioHandler extends BaseAudioHandler {
  SpotyFaAudioHandler(
    this.player, {
    Future<void> Function()? onNext,
    Future<void> Function()? onPrevious,
  }) : _onNext = onNext,
       _onPrevious = onPrevious {
    player.playbackEventStream.listen(_broadcastState);
    player.durationStream.listen(_updateDuration);
    player.currentIndexStream.listen(_updateCurrentIndex);
  }

  final AudioPlayer player;

  /// کال‌بک‌های آهنگ بعدی/قبلی - به متدهای سرویس وصل میشن
  /// استفاده از backing fields برای امکان آپدیت بعد از اتصال
  Future<void> Function()? _onNext;
  Future<void> Function()? _onPrevious;

  Future<void> Function()? get onNext => _onNext;
  Future<void> Function()? get onPrevious => _onPrevious;

  /// آپدیت کال‌بک‌ها بعد از اتصال (استفاده در AudioPlayerService)
  void setCallbacks({
    Future<void> Function()? onNext,
    Future<void> Function()? onPrevious,
  }) {
    _onNext = onNext;
    _onPrevious = onPrevious;
  }

  static const Map<ProcessingState, AudioProcessingState> _processingStateMap =
      {
    ProcessingState.idle: AudioProcessingState.idle,
    ProcessingState.loading: AudioProcessingState.loading,
    ProcessingState.buffering: AudioProcessingState.buffering,
    ProcessingState.ready: AudioProcessingState.ready,
    ProcessingState.completed: AudioProcessingState.completed,
  };

  @override
  Future<void> play() async {
    await super.play(); // Start foreground service
    await player.play();
  }

  @override
  Future<void> pause() async {
    await super.pause(); // Handle foreground service
    await player.pause();
  }

  @override
  Future<void> stop() async {
    await player.stop();
    await super.stop(); // Stop foreground service
  }

  @override
  Future<void> seek(Duration position) async {
    await super.seek(position);
    await player.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    await super.skipToNext();
    if (onNext != null) {
      await onNext!();
    } else {
      await player.seekToNext();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    await super.skipToPrevious();
    if (onPrevious != null) {
      await onPrevious!();
    } else {
      await player.seekToPrevious();
    }
  }

  @override
  Future<void> fastForward() async {
    await super.fastForward();
    await player.seek(Duration(seconds: player.position.inSeconds + 10));
  }

  @override
  Future<void> rewind() async {
    await super.rewind();
    await player.seek(Duration(seconds: player.position.inSeconds - 10));
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final loopMode = switch (repeatMode) {
      AudioServiceRepeatMode.none => LoopMode.off,
      AudioServiceRepeatMode.all => LoopMode.all,
      AudioServiceRepeatMode.one => LoopMode.one,
      _ => LoopMode.off,
    };
    await player.setLoopMode(loopMode);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    await player.setShuffleModeEnabled(shuffleMode == AudioServiceShuffleMode.all);
  }

  // =============================================
  // 🔄 Update current index from player
  // =============================================
  void _updateCurrentIndex(int? index) {
    if (index != null) {
      // The queue will be updated by the audio_player_service
      // This ensures proper sync with MediaItem
    }
  }

  // =============================================
  // 🔄 هماهنگ کردن وضعیت نوتیفیکیشن با پلیر
  // =============================================
  void _updateDuration(Duration? duration) {
    final item = mediaItem.value;
    if (item != null && duration != null) {
      mediaItem.add(item.copyWith(duration: duration));
    }
  }

  void _broadcastState(PlaybackEvent event) {
    playbackState.add(
      (playbackState.valueOrNull ?? PlaybackState()).copyWith(
        controls: [
          MediaControl.skipToPrevious,
          player.playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.playPause,
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: _processingStateMap[event.processingState]!,
        playing: player.playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
      ),
    );
  }
}
