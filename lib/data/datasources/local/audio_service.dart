import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

/// =============================================
/// 🎧 اتصال just_audio به audio_service
/// برای نوتیفیکیشن، قفل صفحه و کنترل‌های فیزیکی
/// =============================================
class SpotyFaAudioHandler extends BaseAudioHandler {
  SpotyFaAudioHandler(
    this.player, {
    this.onNext,
    this.onPrevious,
  }) {
    player.playbackEventStream.listen(_broadcastState);
    player.durationStream.listen(_updateDuration);
  }

  final AudioPlayer player;

  /// کال‌بک‌های آهنگ بعدی/قبلی - به متدهای سرویس وصل میشن
  final Future<void> Function()? onNext;
  final Future<void> Function()? onPrevious;

  static const Map<ProcessingState, AudioProcessingState> _processingStateMap =
      {
    ProcessingState.idle: AudioProcessingState.idle,
    ProcessingState.loading: AudioProcessingState.loading,
    ProcessingState.buffering: AudioProcessingState.buffering,
    ProcessingState.ready: AudioProcessingState.ready,
    ProcessingState.completed: AudioProcessingState.completed,
  };

  @override
  Future<void> play() => player.play();

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> stop() async {
    await player.stop();
    return super.stop();
  }

  @override
  Future<void> seek(Duration position) => player.seek(position);

  @override
  Future<void> skipToNext() async {
    if (onNext != null) {
      await onNext!();
    } else {
      await player.seekToNext();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (onPrevious != null) {
      await onPrevious!();
    } else {
      await player.seekToPrevious();
    }
  }

  @override
  Future<void> fastForward() async {
    await player.seek(Duration(seconds: player.position.inSeconds + 10));
  }

  @override
  Future<void> rewind() async {
    await player.seek(Duration(seconds: player.position.inSeconds - 10));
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
