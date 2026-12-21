import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:spotyfa/core/platform/platform_capabilities.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/core/utils/responsive.dart';
import 'package:spotyfa/core/utils/time_formatter.dart';
import 'package:spotyfa/data/datasources/local/audio_player_service.dart';
import 'package:spotyfa/data/datasources/local/isar_service.dart';
import 'package:spotyfa/data/models/song_model.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';
import 'package:spotyfa/presentation/providers/player_providers.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

class StoryBackgroundPreset {
  final String id;
  final String nameFa;
  final String nameEn;
  final List<Color> colors;
  final Color accentColor;
  final bool isAnimated;
  final bool isMinimalLines;

  const StoryBackgroundPreset({
    required this.id,
    required this.nameFa,
    required this.nameEn,
    required this.colors,
    required this.accentColor,
    this.isAnimated = false,
    this.isMinimalLines = false,
  });
}

const List<StoryBackgroundPreset> _storyPresets = [
  StoryBackgroundPreset(
    id: 'aurora',
    nameFa: 'شفق قطبی',
    nameEn: 'Aurora',
    colors: [Color(0xFF062825), Color(0xFF0D4E47), Color(0xFF1A1446)],
    accentColor: Color(0xFF2DD4BF),
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'neon',
    nameFa: 'نئون ویو',
    nameEn: 'Neon Wave',
    colors: [Color(0xFF23083A), Color(0xFF701A75), Color(0xFF0B2545)],
    accentColor: Color(0xFFE879F9),
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'sunset',
    nameFa: 'غروب',
    nameEn: 'Liquid Sunset',
    colors: [Color(0xFF451020), Color(0xFFB43E29), Color(0xFF2B122A)],
    accentColor: Color(0xFFFB923C),
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'emerald',
    nameFa: 'زمرد شب',
    nameEn: 'Emerald',
    colors: [Color(0xFF09120D), Color(0xFF0D2E1D), Color(0xFF060807)],
    accentColor: AppColors.primary,
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'prism',
    nameFa: 'هولوگرام',
    nameEn: 'Prism Holo',
    colors: [Color(0xFF1E2952), Color(0xFF4C1D95), Color(0xFF0F766E)],
    accentColor: Color(0xFF67E8F9),
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'velvet',
    nameFa: 'مخمل سرخ',
    nameEn: 'Velvet Rose',
    colors: [Color(0xFF340B1A), Color(0xFF6D1732), Color(0xFF160912)],
    accentColor: Color(0xFFFB7185),
    isAnimated: false,
  ),
  StoryBackgroundPreset(
    id: 'pastel',
    nameFa: 'پاستل ابری',
    nameEn: 'Pastel Dream',
    colors: [Color(0xFF2E294E), Color(0xFF4A4E69), Color(0xFF3A5A6B)],
    accentColor: Color(0xFFC4B5FD),
    isAnimated: true,
  ),
  StoryBackgroundPreset(
    id: 'ocean',
    nameFa: 'اقیانوس',
    nameEn: 'Deep Ocean',
    colors: [Color(0xFF041527), Color(0xFF0B3B5E), Color(0xFF040C17)],
    accentColor: Color(0xFF38BDF8),
    isAnimated: false,
  ),
  StoryBackgroundPreset(
    id: 'noir',
    nameFa: 'مینیمال',
    nameEn: 'Minimal Noir',
    colors: [Color(0xFF141414), Color(0xFF1F1F22), Color(0xFF0B0B0C)],
    accentColor: Color(0xFFE5E7EB),
    isAnimated: false,
    isMinimalLines: true,
  ),
  StoryBackgroundPreset(
    id: 'golden',
    nameFa: 'ساعت طلایی',
    nameEn: 'Golden Hour',
    colors: [Color(0xFF2B1B0E), Color(0xFF5C3414), Color(0xFF171009)],
    accentColor: Color(0xFFFBBF24),
    isAnimated: false,
  ),
];

enum _StoryExportMode { photo, video }

class _StoryExportCancelled implements Exception {
  const _StoryExportCancelled();
}

class StoryShareScreen extends ConsumerStatefulWidget {
  final SongModel initialSong;

  const StoryShareScreen({super.key, required this.initialSong});

  @override
  ConsumerState<StoryShareScreen> createState() => _StoryShareScreenState();
}

class _StoryShareScreenState extends ConsumerState<StoryShareScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final GlobalKey _storyBoundaryKey = GlobalKey();
  final GlobalKey _storyForegroundKey = GlobalKey();
  final GlobalKey _storyTimelineFooterKey = GlobalKey();
  static const MethodChannel _videoChannel = MethodChannel(
    'com.spotyfa.app/story_video',
  );
  static const MethodChannel _mediaChannel = MethodChannel(
    'com.spotyfa.app/media_files',
  );

  late final AnimationController _bgAnimController;
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  late final AudioPlayerService _audioPlayerService;
  StreamSubscription<StoryPreviewPlaybackState>? _storyPreviewStateSub;
  final ValueNotifier<int> _previewPositionMsNotifier = ValueNotifier<int>(
    0,
  );

  late int _boundAudioId;
  int _selectedPresetIndex = 0;
  int _segmentStartMs = 0;
  int _segmentDurationMs = 15000;
  _StoryExportMode _exportMode = _StoryExportMode.photo;
  Uint8List? _customArtworkBytes;
  bool _isPickingArtwork = false;
  bool _isExporting = false;
  bool _isSavingToGallery = false;
  bool _isSavingMetadata = false;
  bool _isPreviewing = false;
  double _exportProgress = 0;
  bool _cancelVideoRequested = false;
  int _timelineStepMs = 1000;
  int? _dragOriginStartMs;
  int? _dragOriginEndMs;
  bool _isRangeMiddleDragging = false;
  double _rangeMiddleDragStartGlobalX = 0;
  double _rangeMiddleDragTrackWidth = 1;
  int _rangeMiddleDragOriginStartMs = 0;
  int _rangeMiddleDragOriginEndMs = 0;
  int _rangeMiddleDragTotalMs = 0;
  bool _rangeMiddleDragReversed = false;

  static const int _defaultSegmentDurationMs = 15000;
  static const int _videoWidth = 720;
  static const int _videoHeight = 1280;
  static const int _videoFps = 24;
  static const List<int> _timelineStepChoicesMs = [1000, 5000];
  static const List<int> _photoDurationChoicesMs = [
    5000,
    10000,
    15000,
    30000,
    60000,
  ];
  static const List<int> _videoDurationChoicesMs = [
    5000,
    10000,
    15000,
    30000,
  ];

  static const String _instagramIconSvg = '''
<svg viewBox="0 0 16 16" xmlns="http://www.w3.org/2000/svg">
  <path fill="#000000" d="M8 0C5.829 0 5.556.01 4.703.048 3.85.088 3.269.222 2.76.42a3.9 3.9 0 0 0-1.417.923A3.9 3.9 0 0 0 .42 2.76C.222 3.268.087 3.85.048 4.7.01 5.555 0 5.827 0 8.001c0 2.172.01 2.444.048 3.297.04.852.174 1.433.372 1.942.205.526.478.972.923 1.417.444.445.89.719 1.416.923.51.198 1.09.333 1.942.372C5.555 15.99 5.827 16 8 16s2.444-.01 3.298-.048c.851-.04 1.434-.174 1.943-.372a3.9 3.9 0 0 0 1.416-.923c.445-.445.718-.891.923-1.417.197-.509.332-1.09.372-1.942C15.99 10.445 16 10.173 16 8s-.01-2.445-.048-3.299c-.04-.851-.175-1.433-.372-1.941a3.9 3.9 0 0 0-.923-1.417A3.9 3.9 0 0 0 13.24.42c-.51-.198-1.092-.333-1.943-.372C10.443.01 10.172 0 7.998 0zm-.717 1.442h.718c2.136 0 2.389.007 3.232.046.78.035 1.204.166 1.486.275.373.145.64.319.92.599.28.28.453.546.598.92.11.281.24.705.275 1.485.039.843.047 1.096.047 3.231s-.008 2.389-.047 3.232c-.035.78-.166 1.203-.275 1.485a2.5 2.5 0 0 1-.599.919c-.28.28-.546.453-.92.598-.28.11-.704.24-1.485.276-.843.038-1.096.047-3.232.047s-2.39-.009-3.233-.047c-.78-.036-1.203-.166-1.485-.276a2.5 2.5 0 0 1-.92-.598 2.5 2.5 0 0 1-.6-.92c-.109-.281-.24-.705-.275-1.485-.038-.843-.046-1.096-.046-3.233s.008-2.388.046-3.231c.036-.78.166-1.204.276-1.486.145-.373.319-.64.599-.92.28-.28.546-.453.92-.598.282-.11.705-.24 1.485-.276.738-.034 1.024-.044 2.515-.045zm4.988 1.328a.96.96 0 1 0 0 1.92.96.96 0 0 0 0-1.92m-4.27 1.122a4.109 4.109 0 1 0 0 8.217 4.109 4.109 0 0 0 0-8.217m0 1.441a2.667 2.667 0 1 1 0 5.334 2.667 2.667 0 0 1 0-5.334"/>
</svg>
''';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _boundAudioId = widget.initialSong.audioId;
    _titleController = TextEditingController(text: widget.initialSong.title);
    _artistController = TextEditingController(text: widget.initialSong.artist);
    _audioPlayerService = ref.read(audioPlayerServiceProvider);
    _storyPreviewStateSub = _audioPlayerService.storyPreviewStateStream
        .listen(_handleStoryPreviewPlaybackState);

    _bgAnimController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    );
    _resumeBackgroundAnimationIfNeeded();
    _videoChannel.setMethodCallHandler(_handleVideoChannelCall);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_isExporting && _exportMode == _StoryExportMode.video) {
      unawaited(_cancelVideoExportNative());
    }
    unawaited(_storyPreviewStateSub?.cancel());
    _storyPreviewStateSub = null;
    unawaited(_audioPlayerService.stopStoryPreview(restoreMainPlayback: true));
    _previewPositionMsNotifier.dispose();
    _videoChannel.setMethodCallHandler(null);
    _bgAnimController.dispose();
    _titleController.dispose();
    _artistController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _resumeBackgroundAnimationIfNeeded();
      return;
    }
    _bgAnimController.stop();
    if (_isPreviewing) {
      unawaited(_audioPlayerService.pauseStoryPreview());
      if (mounted) {
        setState(() => _isPreviewing = false);
      }
    }
  }

  void _resumeBackgroundAnimationIfNeeded() {
    if (_isExporting) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    final preset = _storyPresets[_selectedPresetIndex];
    if (preset.isAnimated && !_bgAnimController.isAnimating) {
      _bgAnimController.repeat();
    }
  }

  void _handleStoryPreviewPlaybackState(StoryPreviewPlaybackState state) {
    if (!mounted) return;
    if (!state.isSessionActive) {
      if (_isPreviewing) {
        setState(() => _isPreviewing = false);
      }
      return;
    }
    if (state.songAudioId != _boundAudioId) return;
    final positionMs = state.position.inMilliseconds;
    if (state.isPlaying) {
      _previewPositionMsNotifier.value = positionMs;
      if (!_isPreviewing) {
        setState(() => _isPreviewing = true);
      }
    } else if (_isPreviewing) {
      _previewPositionMsNotifier.value = positionMs;
      setState(() => _isPreviewing = false);
    }
  }

  Future<Uint8List> _captureBoundaryPng(GlobalKey boundaryKey) async {
    RenderRepaintBoundary? boundary;
    for (var attempt = 0; attempt < 2; attempt++) {
      await WidgetsBinding.instance.endOfFrame;
      boundary =
          boundaryKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary != null) break;
      debugPrint(
        'STORY_STUDIO: capture attempt ${attempt + 1} failed - '
        'boundary unavailable',
      );
    }
    final resolvedBoundary = boundary;
    if (resolvedBoundary == null) {
      throw StateError('Story preview boundary is not mounted.');
    }

    // Render 9:16 composition targeting crisp 1080px-wide output.
    final renderWidth = resolvedBoundary.size.width > 0
        ? resolvedBoundary.size.width
        : 340.0;
    final pixelRatio = (1080.0 / renderWidth).clamp(2.5, 4.0).toDouble();
    final ui.Image image = await resolvedBoundary.toImage(
      pixelRatio: pixelRatio,
    );
    try {
      final ByteData? byteData = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (byteData == null) {
        throw StateError('Failed to encode story PNG.');
      }
      return byteData.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<dynamic> _handleVideoChannelCall(MethodCall call) async {
    if (call.method != 'storyVideoProgress') return null;
    final args = call.arguments;
    double? progress;
    if (args is Map) {
      final value = args['progress'];
      if (value is num) progress = value.toDouble();
    } else if (args is num) {
      progress = args.toDouble();
    }
    final resolvedProgress = progress;
    if (resolvedProgress != null &&
        mounted &&
        _isExporting &&
        _exportMode == _StoryExportMode.video) {
      setState(
        () => _exportProgress = resolvedProgress
            .clamp(0.0, 1.0)
            .toDouble(),
      );
    }
    return null;
  }

  Future<void> _cancelVideoExportNative() async {
    try {
      await _videoChannel.invokeMethod<void>('cancelStoryVideoExport');
    } catch (_) {}
  }

  void _cancelExport() {
    if (!_isExporting || _exportMode != _StoryExportMode.video) return;
    if (!_cancelVideoRequested) {
      setState(() => _cancelVideoRequested = true);
    }
    unawaited(_cancelVideoExportNative());
  }

  void _pausePreviewForRangeChange() {
    if (_isPreviewing) {
      unawaited(_audioPlayerService.pauseStoryPreview());
    }
  }

  void _syncWithActiveSong(SongModel? activeSong) {
    if (activeSong == null) return;
    if (activeSong.audioId != _boundAudioId) {
      if (_isPreviewing || _audioPlayerService.isStoryPreviewSessionActive) {
        unawaited(
          _audioPlayerService.stopStoryPreview(restoreMainPlayback: false),
        );
      }
      _boundAudioId = activeSong.audioId;
      _titleController.text = activeSong.title;
      _artistController.text = activeSong.artist;
      _segmentStartMs = 0;
      _segmentDurationMs = _defaultSegmentDurationMs;
      _customArtworkBytes = null;
      _isPreviewing = false;
      _previewPositionMsNotifier.value = 0;
      _resumeBackgroundAnimationIfNeeded();
    }
  }

  List<int> _durationChoicesFor(_StoryExportMode mode) {
    return mode == _StoryExportMode.photo
        ? _photoDurationChoicesMs
        : _videoDurationChoicesMs;
  }

  ({int totalMs, int startMs, int endMs, int maxStartMs}) _segmentBounds(
    SongModel song,
    int fallbackDurationMs,
  ) {
    final totalMs = song.duration > 0
        ? song.duration
        : (fallbackDurationMs > 0 ? fallbackDurationMs : 0);
    if (totalMs <= 0) {
      return (totalMs: 0, startMs: 0, endMs: 0, maxStartMs: 0);
    }
    final requestedMs = _segmentDurationMs > 0
        ? _segmentDurationMs
        : _defaultSegmentDurationMs;
    final segmentMs = math.min(totalMs, requestedMs);
    final maxStartMs = math.max(0, totalMs - segmentMs);
    final startMs = _segmentStartMs.clamp(0, maxStartMs).toInt();
    final endMs = (startMs + segmentMs).clamp(0, totalMs).toInt();
    return (
      totalMs: totalMs,
      startMs: startMs,
      endMs: endMs,
      maxStartMs: maxStartMs,
    );
  }

  void _setSegmentStart(int value, int maxStartMs) {
    if (_isExporting) return;
    final clamped = value.clamp(0, math.max(0, maxStartMs)).toInt();
    if (clamped == _segmentStartMs) return;
    _pausePreviewForRangeChange();
    setState(() {
      _segmentStartMs = clamped;
      _isPreviewing = false;
    });
    _previewPositionMsNotifier.value = clamped;
  }

  void _setSegmentDuration(int durationMs, int totalMs) {
    if (_isExporting) return;
    final clampedDuration = totalMs > 0
        ? math.min(durationMs, totalMs)
        : durationMs;
    final maxStartMs = totalMs > 0
        ? math.max(0, totalMs - clampedDuration)
        : 0;
    final clampedStart = _segmentStartMs.clamp(0, maxStartMs).toInt();
    _pausePreviewForRangeChange();
    setState(() {
      _segmentDurationMs = clampedDuration;
      _segmentStartMs = clampedStart;
      _isPreviewing = false;
    });
    _previewPositionMsNotifier.value = clampedStart;
  }

  String _toPersianDigits(int value) {
    const digits = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
    return value
        .toString()
        .split('')
        .map((char) => digits[int.parse(char)])
        .join();
  }

  String _timelineStepLabelForStep(int stepMs, bool isEn) {
    final seconds = stepMs ~/ 1000;
    return isEn
        ? '${seconds}s'
        : '${_toPersianDigits(seconds)} ثانیه';
  }

  String _timelineStepLabel(bool isEn) =>
      _timelineStepLabelForStep(_timelineStepMs, isEn);

  void _selectTimelineStep(int stepMs) {
    if (_isExporting || _timelineStepMs == stepMs) return;
    setState(() => _timelineStepMs = stepMs);
  }

  void _onTimelineDragStart(RangeValues values) {
    if (_isExporting) return;
    _dragOriginStartMs = values.start.round();
    _dragOriginEndMs = values.end.round();
    if (_isPreviewing) {
      _pausePreviewForRangeChange();
      setState(() => _isPreviewing = false);
    }
  }

  void _onTimelineDragEnd(RangeValues _) {
    _dragOriginStartMs = null;
    _dragOriginEndMs = null;
  }

  void _startRangeMiddleDrag(
    LongPressStartDetails details,
    ({int totalMs, int startMs, int endMs, int maxStartMs}) bounds,
    double trackWidth,
    bool reversed,
  ) {
    if (_isExporting || bounds.totalMs <= 0 || bounds.endMs <= bounds.startMs) {
      return;
    }
    _isRangeMiddleDragging = true;
    _rangeMiddleDragStartGlobalX = details.globalPosition.dx;
    _rangeMiddleDragTrackWidth = math.max(1.0, trackWidth);
    _rangeMiddleDragOriginStartMs = bounds.startMs;
    _rangeMiddleDragOriginEndMs = bounds.endMs;
    _rangeMiddleDragTotalMs = bounds.totalMs;
    _rangeMiddleDragReversed = reversed;
    if (_isPreviewing) {
      _pausePreviewForRangeChange();
      setState(() => _isPreviewing = false);
    }
  }

  void _updateRangeMiddleDrag(LongPressMoveUpdateDetails details) {
    if (!_isRangeMiddleDragging || _isExporting) return;
    final totalMs = _rangeMiddleDragTotalMs;
    final trackWidth = _rangeMiddleDragTrackWidth;
    if (totalMs <= 0 || trackWidth <= 1) return;
    final deltaPx = details.globalPosition.dx - _rangeMiddleDragStartGlobalX;
    final directedDeltaPx = _rangeMiddleDragReversed ? -deltaPx : deltaPx;
    final rawDeltaMs = directedDeltaPx / trackWidth * totalMs;
    final step = _timelineStepMs;
    final steppedDeltaMs = (rawDeltaMs / step).round() * step;
    final duration = _rangeMiddleDragOriginEndMs -
        _rangeMiddleDragOriginStartMs;
    final maxStartMs = math.max(0, totalMs - duration);
    final newStart = (_rangeMiddleDragOriginStartMs + steppedDeltaMs)
        .clamp(0, maxStartMs)
        .toInt();
    if (newStart == _segmentStartMs && duration == _segmentDurationMs) return;
    setState(() {
      _segmentStartMs = newStart;
      _segmentDurationMs = duration;
      _isPreviewing = false;
    });
    _previewPositionMsNotifier.value = newStart;
  }

  void _endRangeMiddleDrag(LongPressEndDetails _) {
    _isRangeMiddleDragging = false;
  }

  void _cancelRangeMiddleDrag() {
    _isRangeMiddleDragging = false;
  }

  void _updateTimelineRange(
    RangeValues values,
    int totalMs,
    int maxDurationMs,
    int currentStartMs,
    int currentEndMs,
  ) {
    if (_isExporting || totalMs <= 0) return;
    final step = _timelineStepMs;
    final minSpan = math.min(1000, totalMs);
    final maxSpan = math.max(minSpan, math.min(maxDurationMs, totalMs));
    final originStart = _dragOriginStartMs ?? currentStartMs;
    final originEnd = _dragOriginEndMs ?? currentEndMs;

    final startDeltaFromCurrent = (values.start - currentStartMs).abs();
    final endDeltaFromCurrent = (values.end - currentEndMs).abs();
    if (startDeltaFromCurrent < 0.01 && endDeltaFromCurrent < 0.01) return;

    final draggingStart = startDeltaFromCurrent >= endDeltaFromCurrent;
    int start;
    int end;
    if (draggingStart) {
      final rawDelta = values.start - originStart;
      final steppedDelta = (rawDelta / step).round() * step;
      final rawStart = originStart + steppedDelta;
      final minStart = math.max(0, originEnd - maxSpan);
      final maxStart = math.max(minStart, originEnd - minSpan);
      start = rawStart.clamp(minStart, maxStart).toInt();
      end = originEnd;
    } else {
      final rawDelta = values.end - originEnd;
      final steppedDelta = (rawDelta / step).round() * step;
      final rawEnd = originEnd + steppedDelta;
      final minEnd = originStart + minSpan;
      final maxEnd = math.max(minEnd, math.min(totalMs, originStart + maxSpan));
      end = rawEnd.clamp(minEnd, maxEnd).toInt();
      start = originStart;
    }

    start = start.clamp(0, totalMs).toInt();
    end = end.clamp(0, totalMs).toInt();
    final span = end - start;
    if (span < minSpan) {
      end = math.min(totalMs, start + minSpan);
      start = math.max(0, end - minSpan);
    } else if (span > maxSpan) {
      end = math.min(totalMs, start + maxSpan);
      start = math.max(0, end - maxSpan);
    }
    final duration = end - start;
    if (start == _segmentStartMs && duration == _segmentDurationMs) return;
    if (_isPreviewing) {
      _pausePreviewForRangeChange();
    }
    setState(() {
      _segmentStartMs = start;
      _segmentDurationMs = duration;
      _isPreviewing = false;
    });
    _previewPositionMsNotifier.value = start;
  }

  void _selectMode(_StoryExportMode mode, int totalMs) {
    if (_exportMode == mode || _isExporting) return;
    final maxAllowed = _durationChoicesFor(mode).last;
    var nextDuration = math.min(_segmentDurationMs, maxAllowed);
    if (totalMs > 0) {
      nextDuration = math.min(nextDuration, totalMs);
    }
    final maxStartMs = totalMs > 0
        ? math.max(0, totalMs - nextDuration)
        : 0;
    final nextStart = _segmentStartMs.clamp(0, maxStartMs).toInt();
    _pausePreviewForRangeChange();
    setState(() {
      _exportMode = mode;
      _segmentDurationMs = nextDuration;
      _segmentStartMs = nextStart;
      _isPreviewing = false;
    });
    _previewPositionMsNotifier.value = nextStart;
  }

  Future<void> _togglePreview(
    SongModel song,
    int startMs,
    int endMs,
    bool isEn,
  ) async {
    if (_isExporting) return;
    final durationMs = endMs - startMs;
    if (durationMs <= 0) return;
    if (_isPreviewing) {
      await _audioPlayerService.pauseStoryPreview();
      if (!mounted) return;
      if (_isPreviewing) {
        setState(() => _isPreviewing = false);
      }
      return;
    }
    final started = await _audioPlayerService.playStoryPreview(
      song: song,
      start: Duration(milliseconds: startMs),
      end: Duration(milliseconds: endMs),
    );
    if (!mounted) return;
    if (!started) {
      _showStorySnack(
        isEn
            ? 'Could not play the preview audio for this song.'
            : 'امکان پخش صدای پیش‌نمایش این آهنگ وجود ندارد.',
        isError: true,
      );
      if (_isPreviewing) {
        setState(() => _isPreviewing = false);
      }
      return;
    }
    _previewPositionMsNotifier.value = startMs;
    if (!_isPreviewing) {
      setState(() => _isPreviewing = true);
    }
  }

  Future<void> _pickStoryArtwork(bool isEn) async {
    if (_isPickingArtwork || _isExporting) return;
    final boundAudioId = _boundAudioId;
    setState(() => _isPickingArtwork = true);

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;

      final file = result.files.single;
      Uint8List? bytes = file.bytes;
      if (bytes == null && file.path != null) {
        final pickedFile = File(file.path!);
        if (await pickedFile.exists()) {
          bytes = await pickedFile.readAsBytes();
        }
      }
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('Empty image selection.');
      }
      final imageBytes = bytes;
      if (imageBytes.lengthInBytes > 20 * 1024 * 1024) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn
                  ? 'Selected image is too large. Please choose a smaller image.'
                  : 'حجم تصویر انتخاب‌شده زیاد است. لطفاً تصویر کوچک‌تری انتخاب کنید.',
            ),
            backgroundColor: AppColors.error,
          ),
        );
        return;
      }

      final codec = await ui.instantiateImageCodec(imageBytes);
      try {
        final frame = await codec.getNextFrame();
        final width = frame.image.width;
        final height = frame.image.height;
        frame.image.dispose();
        if (width <= 0 || height <= 0) {
          throw const FormatException('Invalid image dimensions.');
        }
      } finally {
        codec.dispose();
      }

      if (!mounted || boundAudioId != _boundAudioId) return;
      await precacheImage(
        ResizeImage(
          MemoryImage(imageBytes),
          width: 1440,
          allowUpscaling: false,
        ),
        context,
      );
      if (!mounted || boundAudioId != _boundAudioId) return;
      setState(() => _customArtworkBytes = imageBytes);
    } catch (_) {
      if (!mounted || boundAudioId != _boundAudioId) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not use the selected image. Please choose a valid image.'
                : 'امکان استفاده از تصویر انتخاب‌شده وجود ندارد. لطفاً تصویر معتبر انتخاب کنید.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isPickingArtwork = false);
    }
  }

  void _selectPreset(int index) {
    if (_isExporting) return;
    setState(() => _selectedPresetIndex = index);
    final preset = _storyPresets[index];
    if (preset.isAnimated) {
      if (!_bgAnimController.isAnimating) {
        _bgAnimController.repeat();
      }
    } else {
      if (_bgAnimController.isAnimating) {
        _bgAnimController.stop();
      }
    }
  }

  Future<void> _saveMetadataToLibrary(SongModel song, bool isEn) async {
    if (_isExporting) return;
    final newTitle = _titleController.text.trim();
    final newArtist = _artistController.text.trim();
    if (newTitle.isEmpty || newArtist.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Title and artist cannot be empty.'
                : 'نام آهنگ و نام هنرمند نمی‌تواند خالی باشد.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
      return;
    }

    setState(() => _isSavingMetadata = true);
    try {
      final isarService = ref.read(isarServiceProvider);
      final record = await isarService.getSongByAudioId(song.audioId);
      if (record != null) {
        record.title = newTitle;
        record.artist = newArtist;
        await isarService.updateSong(record);
      } else {
        song.title = newTitle;
        song.artist = newArtist;
        await isarService.updateSong(song);
      }
      ref
          .read(playerNotifierProvider.notifier)
          .updateSongMetadata(song.audioId, title: newTitle, artist: newArtist);
      ref.invalidate(songsListProvider);
      ref.invalidate(artistsListProvider);
      ref.invalidate(favoriteSongsProvider);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Song info saved to your library.'
                : 'مشخصات آهنگ در کتابخانه ذخیره شد.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Could not save changes to library.'
                : 'امکان ذخیره تغییرات در کتابخانه وجود ندارد.',
          ),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSavingMetadata = false);
    }
  }

  Future<Uint8List> _captureStoryBoundaryPng() =>
      _captureBoundaryPng(_storyBoundaryKey);

  Future<Uint8List> _captureStoryForegroundPng() =>
      _captureBoundaryPng(_storyForegroundKey);

  Map<String, double>? _measureStoryTimelineMetrics() {
    final foregroundContext = _storyForegroundKey.currentContext;
    final footerContext = _storyTimelineFooterKey.currentContext;
    if (foregroundContext == null || footerContext == null) return null;
    final foregroundBox =
        foregroundContext.findRenderObject() as RenderBox?;
    final footerBox = footerContext.findRenderObject() as RenderBox?;
    if (foregroundBox == null ||
        footerBox == null ||
        !foregroundBox.hasSize ||
        !footerBox.hasSize ||
        foregroundBox.size.width <= 0) {
      return null;
    }
    final topLeft = footerBox.localToGlobal(
      Offset.zero,
      ancestor: foregroundBox,
    );
    final scale = foregroundBox.size.width;
    return <String, double>{
      'left': topLeft.dx / scale,
      'top': topLeft.dy / scale,
      'width': footerBox.size.width / scale,
      'height': footerBox.size.height / scale,
      'barHeight': 4.0 / scale,
      'gap': 6.0 / scale,
      'fontSize': 10.0 / scale,
    };
  }

  Future<void> _saveStoryToGallery(
    SongModel song,
    ({int totalMs, int startMs, int endMs, int maxStartMs}) bounds,
    bool isEn,
  ) {
    return _exportAndShareStory(song, bounds, isEn, saveToGallery: true);
  }

  void _showStorySnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColors.error : null,
      ),
    );
  }

  String _storyErrorMessage({
    required bool isEn,
    required bool isVideo,
    required bool saveToGallery,
    required String stage,
    String? errorCode,
  }) {
    if (errorCode == 'PERMISSION_DENIED') {
      return isEn
          ? 'Storage permission is required to save to Gallery.'
          : 'برای ذخیره در گالری، دسترسی حافظه لازم است.';
    }
    if (saveToGallery) {
      return isVideo
          ? (isEn
                ? 'Could not save the story video to Gallery. Please try again.'
                : 'امکان ذخیره ویدیوی استوری در گالری وجود ندارد.')
          : (isEn
                ? 'Could not save the story photo to Gallery. Please try again.'
                : 'امکان ذخیره عکس استوری در گالری وجود ندارد.');
    }
    if (stage == 'video_export') {
      return isEn
          ? 'Could not create the story video. Please try again.'
          : 'امکان ساخت ویدیوی استوری وجود ندارد.';
    }
    if (stage == 'capture') {
      return isEn
          ? 'Could not prepare the story preview. Please try again.'
          : 'امکان آماده‌سازی پیش‌نمایش استوری وجود ندارد.';
    }
    return isVideo
        ? (isEn
              ? 'Could not create or share the story video. Please try again.'
              : 'امکان ساخت یا اشتراک‌گذاری ویدیوی استوری وجود ندارد.')
        : (isEn
              ? 'Could not share the story photo. Please try again.'
              : 'امکان اشتراک‌گذاری عکس استوری وجود ندارد.');
  }

  Future<void> _exportWindowsStoryPhoto({required bool isEn}) async {
    if (_isExporting || _isSavingToGallery) return;
    if (_isPreviewing) {
      await _audioPlayerService.pauseStoryPreview();
    }
    if (_bgAnimController.isAnimating) {
      _bgAnimController.stop();
    }
    if (!mounted) return;
    setState(() {
      _isExporting = true;
      _isSavingToGallery = false;
      _exportProgress = 0;
      _isPreviewing = false;
    });
    try {
      final bytes = await _captureStoryBoundaryPng();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final selectedPath = await FilePicker.platform.saveFile(
        dialogTitle: isEn ? 'Save Story Photo' : 'ذخیره عکس استوری',
        fileName: 'spotyfa_story_$stamp.png',
        type: FileType.custom,
        allowedExtensions: const ['png'],
        lockParentWindow: true,
      );
      if (selectedPath == null || selectedPath.trim().isEmpty) {
        if (!mounted) return;
        _showStorySnack(
          isEn ? 'Story photo export cancelled.' : 'خروجی عکس استوری لغو شد.',
        );
        return;
      }
      var outputPath = selectedPath.trim();
      if (!outputPath.toLowerCase().endsWith('.png')) {
        outputPath = '$outputPath.png';
      }
      final file = File(outputPath);
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      _showStorySnack(
        isEn
            ? 'Story photo saved to: $outputPath'
            : 'عکس استوری ذخیره شد: $outputPath',
      );
    } catch (error) {
      debugPrint('STORY_STUDIO: Windows photo export failed: $error');
      if (!mounted) return;
      _showStorySnack(
        isEn
            ? 'Could not save the story photo. Please try another location.'
            : 'امکان ذخیره عکس استوری وجود ندارد. مکان دیگری را امتحان کنید.',
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
          _isSavingToGallery = false;
          _exportProgress = 0;
        });
        _resumeBackgroundAnimationIfNeeded();
      }
    }
  }

  Future<void> _exportAndShareStory(
    SongModel song,
    ({int totalMs, int startMs, int endMs, int maxStartMs}) bounds,
    bool isEn, {
    bool saveToGallery = false,
  }) async {
    if (_isExporting || _isSavingToGallery) return;
    final durationMs = bounds.endMs - bounds.startMs;
    if (durationMs <= 0) {
      _showStorySnack(
        isEn
            ? 'Choose a valid song segment before exporting.'
            : 'پیش از خروجی‌گرفتن، بخش معتبری از آهنگ را انتخاب کنید.',
        isError: true,
      );
      return;
    }

    if (isWindowsDesktop) {
      if (_exportMode == _StoryExportMode.video) {
        _showStorySnack(
          isEn
              ? 'MP4 video export is not available on Windows in this build. Choose Photo to save a PNG.'
              : 'خروجی ویدیوی MP4 در این نسخه ویندوز در دسترس نیست. برای ذخیره PNG حالت عکس را انتخاب کنید.',
          isError: true,
        );
        return;
      }
      await _exportWindowsStoryPhoto(isEn: isEn);
      return;
    }

    final rawTitle = _titleController.text.trim();
    final rawArtist = _artistController.text.trim();
    final shareTitle = rawTitle.isEmpty ? song.title : rawTitle;
    final shareArtist = rawArtist.isEmpty ? song.artist : rawArtist;
    final isVideo = _exportMode == _StoryExportMode.video;
    final operation = saveToGallery ? 'save_to_gallery' : 'share';
    final mediaType = isVideo ? 'video' : 'photo';
    String stage = 'prepare';

    debugPrint(
      'STORY_STUDIO: $operation started ($mediaType, ${durationMs}ms)',
    );

    if (_isPreviewing) {
      await _audioPlayerService.pauseStoryPreview();
    }
    if (_bgAnimController.isAnimating) {
      _bgAnimController.stop();
    }
    setState(() {
      _isExporting = true;
      _isSavingToGallery = saveToGallery;
      _exportProgress = 0;
      _cancelVideoRequested = false;
      _isPreviewing = false;
    });

    String? baseImagePath;
    String? outputPath;
    String? galleryTempPath;
    var keepOutputFile = false;
    try {
      final tempDir = await getTemporaryDirectory();
      await _pruneOldStoryTempFiles(tempDir);

      if (isVideo && song.uri.trim().isEmpty) {
        throw StateError('Song has no playable audio source.');
      }

      stage = 'capture';
      final stamp = DateTime.now().millisecondsSinceEpoch;
      if (!isVideo) {
        final bytes = await _captureStoryBoundaryPng();
        outputPath = p.join(tempDir.path, 'spotyfa_story_$stamp.png');
        await File(outputPath).writeAsBytes(bytes, flush: true);
      } else {
        outputPath = p.join(tempDir.path, 'spotyfa_story_$stamp.mp4');
        baseImagePath = p.join(
          tempDir.path,
          'spotyfa_story_base_$stamp.png',
        );
        final preset = _storyPresets[_selectedPresetIndex];
        final foregroundBytes = await _captureStoryForegroundPng();
        await File(baseImagePath).writeAsBytes(
          foregroundBytes,
          flush: true,
        );
        if (_cancelVideoRequested) throw const _StoryExportCancelled();

        final rawUri = song.uri.trim();
        final parsedUri = Uri.tryParse(rawUri);
        final audioUri = (parsedUri == null || parsedUri.scheme.isEmpty)
            ? Uri.file(rawUri).toString()
            : rawUri;
        final accentRgb = preset.accentColor.toARGB32() & 0xFFFFFF;
        final timelineMetrics = bounds.totalMs > 0
            ? _measureStoryTimelineMetrics()
            : null;

        stage = 'video_export';
        final response = await _videoChannel.invokeMethod<dynamic>(
          'exportStoryVideo',
          {
            'audioUri': audioUri,
            'imagePath': baseImagePath,
            'outputPath': outputPath,
            'startMs': bounds.startMs,
            'durationMs': durationMs,
            'width': _videoWidth,
            'height': _videoHeight,
            'fps': _videoFps,
            'accentColor': accentRgb,
            'backgroundColors': preset.colors
                .map((color) => color.toARGB32() & 0xFFFFFF)
                .toList(),
            'isMinimalLines': preset.isMinimalLines,
            'isAnimated': preset.isAnimated,
            'totalDurationMs': bounds.totalMs,
            'timelineMetrics': timelineMetrics,
            'title': shareTitle,
            'artist': shareArtist,
          },
        );
        if (response is Map && response['cancelled'] == true) {
          throw const _StoryExportCancelled();
        }
        final outFile = File(outputPath);
        if (!await outFile.exists() || await outFile.length() <= 0) {
          throw StateError('Video export did not produce an output file.');
        }
      }

      final resolvedOutputPath = outputPath;
      final mimeType = isVideo ? 'video/mp4' : 'image/png';

      if (saveToGallery) {
        stage = 'save_to_gallery';
        galleryTempPath = resolvedOutputPath;
        await _saveFileToGallery(
          filePath: resolvedOutputPath,
          mimeType: mimeType,
          isVideo: isVideo,
          displayName: p.basename(resolvedOutputPath),
          isEn: isEn,
        );
        debugPrint('STORY_STUDIO: save_to_gallery completed ($mediaType)');
        if (!mounted) return;
        _showStorySnack(
          isEn
              ? (isVideo
                    ? 'Story video saved to Gallery.'
                    : 'Story photo saved to Gallery.')
              : (isVideo
                    ? 'ویدیوی استوری در گالری ذخیره شد.'
                    : 'عکس استوری در گالری ذخیره شد.'),
        );
        return;
      }

      stage = 'share';
      final shareResult = await SharePlus.instance.share(
        ShareParams(
          files: [XFile(resolvedOutputPath, mimeType: mimeType)],
          text: '$shareTitle — $shareArtist',
        ),
      );
      if (shareResult.status == ShareResultStatus.dismissed) {
        debugPrint('STORY_STUDIO: share cancelled by user ($mediaType)');
        if (!mounted) return;
        _showStorySnack(
          isEn ? 'Sharing cancelled.' : 'اشتراک‌گذاری لغو شد.',
        );
        return;
      }
      keepOutputFile = true;
      if (shareResult.status == ShareResultStatus.success) {
        debugPrint('STORY_STUDIO: share completed ($mediaType)');
      } else {
        debugPrint('STORY_STUDIO: share result unavailable ($mediaType)');
      }
    } on _StoryExportCancelled {
      debugPrint('STORY_STUDIO: $operation cancelled ($mediaType)');
      if (!mounted) return;
      _showStorySnack(
        isEn ? 'Video export cancelled.' : 'ساخت ویدیو لغو شد.',
      );
    } on PlatformException catch (error) {
      final cancelled =
          error.code == 'CANCELLED' ||
          (stage == 'video_export' && _cancelVideoRequested);
      debugPrint(
        'STORY_STUDIO: $operation failed at $stage ($mediaType): '
        'code=${error.code} message=${error.message}',
      );
      if (!mounted) return;
      if (cancelled) {
        final cancelMessage = stage == 'video_export'
            ? (isEn ? 'Video export cancelled.' : 'ساخت ویدیو لغو شد.')
            : (isEn ? 'Sharing cancelled.' : 'اشتراک‌گذاری لغو شد.');
        _showStorySnack(cancelMessage);
        return;
      }
      _showStorySnack(
        _storyErrorMessage(
          isEn: isEn,
          isVideo: isVideo,
          saveToGallery: saveToGallery,
          stage: stage,
          errorCode: error.code,
        ),
        isError: true,
      );
    } catch (error) {
      debugPrint(
        'STORY_STUDIO: $operation failed at $stage ($mediaType): $error',
      );
      if (!mounted) return;
      _showStorySnack(
        _storyErrorMessage(
          isEn: isEn,
          isVideo: isVideo,
          saveToGallery: saveToGallery,
          stage: stage,
        ),
        isError: true,
      );
    } finally {
      if (baseImagePath != null) {
        try {
          final baseFile = File(baseImagePath);
          if (await baseFile.exists()) await baseFile.delete();
        } catch (error) {
          debugPrint('STORY_STUDIO: failed to delete base image: $error');
        }
      }
      if (galleryTempPath != null) {
        try {
          final tempFile = File(galleryTempPath);
          if (await tempFile.exists()) await tempFile.delete();
        } catch (error) {
          debugPrint('STORY_STUDIO: failed to delete gallery temp file: $error');
        }
      } else if (!keepOutputFile && outputPath != null) {
        try {
          final tempFile = File(outputPath);
          if (await tempFile.exists()) await tempFile.delete();
        } catch (error) {
          debugPrint('STORY_STUDIO: failed to delete unused output: $error');
        }
      }
      if (mounted) {
        setState(() {
          _isExporting = false;
          _isSavingToGallery = false;
          _exportProgress = 0;
          _cancelVideoRequested = false;
        });
        _resumeBackgroundAnimationIfNeeded();
      }
    }
  }

  Future<void> _saveFileToGallery({
    required String filePath,
    required String mimeType,
    required bool isVideo,
    required String displayName,
    required bool isEn,
  }) async {
    Future<dynamic> invokeSave() {
      return _mediaChannel.invokeMethod<dynamic>('saveMediaToGallery', {
        'filePath': filePath,
        'mimeType': mimeType,
        'isVideo': isVideo,
        'displayName': displayName,
      });
    }

    Future<void> saveAndVerify() async {
      final response = await invokeSave();
      if (response is Map && response['status'] == 'saved') return;
      throw PlatformException(
        code: 'SAVE_FAILED',
        message: 'Gallery save did not report completion.',
      );
    }

    try {
      await saveAndVerify();
    } on PlatformException catch (error) {
      if (error.code != 'PERMISSION_REQUIRED') rethrow;
      debugPrint(
        'STORY_STUDIO: save_to_gallery requires legacy storage permission',
      );
      final status = await Permission.storage.request();
      if (!status.isGranted) {
        throw PlatformException(
          code: 'PERMISSION_DENIED',
          message: isEn
              ? 'Storage permission is required to save to Gallery.'
              : 'برای ذخیره در گالری، دسترسی حافظه لازم است.',
        );
      }
      await saveAndVerify();
    }
  }

  Future<void> _pruneOldStoryTempFiles(Directory tempDir) async {
    try {
      final allFiles = tempDir
          .listSync()
          .whereType<File>()
          .where((f) {
            final name = p.basename(f.path);
            return name.startsWith('spotyfa_story_') &&
                (name.endsWith('.png') || name.endsWith('.mp4'));
          })
          .toList();
      final baseFiles = allFiles
          .where(
            (f) => p.basename(f.path).startsWith('spotyfa_story_base_'),
          )
          .toList();
      final finalFiles = allFiles
          .where(
            (f) => !p.basename(f.path).startsWith('spotyfa_story_base_'),
          )
          .toList();
      for (final file in baseFiles) {
        try {
          await file.delete();
        } catch (_) {}
      }
      if (finalFiles.length <= 4) return;
      finalFiles.sort(
        (a, b) => a.statSync().modified.compareTo(b.statSync().modified),
      );
      for (var i = 0; i < finalFiles.length - 4; i++) {
        try {
          await finalFiles[i].delete();
        } catch (error) {
          debugPrint('STORY_STUDIO: failed to prune old export: $error');
        }
      }
    } catch (error) {
      debugPrint('STORY_STUDIO: failed to prune story temp files: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<SongModel?>(
      playerNotifierProvider.select((s) => s.currentSong),
      (_, next) => _syncWithActiveSong(next),
    );
    final activeSong = ref.watch(
      playerNotifierProvider.select((s) => s.currentSong),
    );

    final song = activeSong ?? widget.initialSong;
    final playerDurationMs = ref.watch(
      playerNotifierProvider.select((s) => s.duration.inMilliseconds),
    );
    final isEn = ref.watch(
      settingsProvider.select((s) => s.localeCode == 'en'),
    );
    final preset = _storyPresets[_selectedPresetIndex];
    final responsive = ResponsiveLayout.of(context);
    final compact = responsive.isSmallPhone;
    final bounds = _segmentBounds(song, playerDurationMs);

    Widget buildStoryPreview(double maxCanvasWidth) {
      final previewDurationMs = bounds.endMs - bounds.startMs;
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxCanvasWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  boxShadow: [
                    BoxShadow(
                      color: preset.accentColor.withValues(alpha: 0.24),
                      blurRadius: 34,
                      spreadRadius: 2,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(26),
                  child: RepaintBoundary(
                    key: _storyBoundaryKey,
                    child: AspectRatio(
                      aspectRatio: 9 / 16,
                      child: _StoryArtworkCanvas(
                        song: song,
                        preset: preset,
                        animation: _bgAnimController,
                        titleListenable: _titleController,
                        artistListenable: _artistController,
                        customArtworkBytes: _customArtworkBytes,
                        segmentStartMs: bounds.startMs,
                        segmentEndMs: bounds.endMs,
                        totalDurationMs: bounds.totalMs,
                        isVideoMode: _exportMode == _StoryExportMode.video,
                        previewPositionListenable: _previewPositionMsNotifier,
                        foregroundBoundaryKey: _storyForegroundKey,
                        timelineFooterKey: _storyTimelineFooterKey,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              ValueListenableBuilder<int>(
                valueListenable: _previewPositionMsNotifier,
                builder: (context, rawPositionMs, _) {
                  final currentMs = rawPositionMs
                      .clamp(bounds.startMs, bounds.endMs)
                      .toInt();
                  final progress = previewDurationMs > 0
                      ? ((currentMs - bounds.startMs) / previewDurationMs)
                            .clamp(0.0, 1.0)
                            .toDouble()
                      : 0.0;
                  return Row(
                    children: [
                      IconButton(
                        key: const ValueKey('story_preview_play_button'),
                        onPressed:
                            _isExporting || previewDurationMs <= 0
                            ? null
                            : () => _togglePreview(
                                song,
                                bounds.startMs,
                                bounds.endMs,
                                isEn,
                              ),
                        tooltip: _isPreviewing
                            ? (isEn ? 'Pause preview' : 'توقف پیش‌نمایش')
                            : (isEn ? 'Play preview' : 'پخش پیش‌نمایش'),
                        style: IconButton.styleFrom(
                          backgroundColor: AppColors.surfaceElevated,
                          foregroundColor: AppColors.primary,
                          disabledForegroundColor: AppColors.textMuted,
                          side: const BorderSide(color: AppColors.border),
                        ),
                        icon: Icon(
                          _isPreviewing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 4,
                            backgroundColor: AppColors.border,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        TimeFormatter.formatMilliseconds(currentMs),
                        style: AppTextStyles.caption.copyWith(
                          color: _isPreviewing
                              ? AppColors.primary
                              : AppColors.textSecondary,
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  );
                },
              ),
              if (_isPreviewing) ...[
                const SizedBox(height: 4),
                Text(
                  isEn
                      ? 'Preview plays the selected audio range. Your main queue stays unchanged.'
                      : 'پیش‌نمایش محدوده انتخاب‌شده را پخش می‌کند و صف پخش اصلی بدون تغییر می‌ماند.',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textMuted,
                    fontSize: 10,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      );
    }

    Widget buildControlsColumn() {
      final durationChoices = _durationChoicesFor(_exportMode);
      final filteredDurations = bounds.totalMs > 0
          ? durationChoices.where((d) => d <= bounds.totalMs).toList()
          : durationChoices;
      final availableDurations =
          filteredDurations.isEmpty && bounds.totalMs > 0
          ? [bounds.totalMs]
          : filteredDurations;
      final maxDurationMs = durationChoices.last;

      Widget buildModeOption({
        required _StoryExportMode mode,
        required IconData icon,
        required String title,
        required String subtitle,
      }) {
        final selected = _exportMode == mode;
        return Expanded(
          child: Semantics(
            button: true,
            selected: selected,
            label: title,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _isExporting
                  ? null
                  : () {
                      if (isWindowsDesktop && mode == _StoryExportMode.video) {
                        _showStorySnack(
                          isEn
                              ? 'MP4 video export is not available on Windows in this build. Photo PNG export is supported.'
                              : 'خروجی ویدیوی MP4 در این نسخه ویندوز در دسترس نیست. خروجی عکس PNG پشتیبانی می‌شود.',
                          isError: true,
                        );
                        return;
                      }
                      _selectMode(mode, bounds.totalMs);
                    },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.primary.withValues(alpha: 0.16)
                      : AppColors.surfaceElevated.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selected ? AppColors.primary : AppColors.border,
                    width: selected ? 1.5 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: 20,
                      color: selected
                          ? AppColors.primary
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: AppTextStyles.caption.copyWith(
                              color: selected
                                  ? AppColors.primary
                                  : Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Story Type (Photo or synchronized MP4 Video)
          GlassContainer(
            solidColor: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.auto_awesome_motion_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isEn ? 'Story Type' : 'نوع استوری',
                        style: AppTextStyles.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  isEn
                      ? 'Share a still photo or export a real MP4 video clip with the selected audio.'
                      : 'یک تصویر ثابت را به اشتراک بگذارید یا یک ویدیوی واقعی MP4 همراه با صدای انتخاب‌شده بسازید.',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    buildModeOption(
                      mode: _StoryExportMode.photo,
                      icon: Icons.photo_camera_outlined,
                      title: isEn ? 'Photo' : 'عکس',
                      subtitle: isEn ? 'High-res PNG' : 'PNG با کیفیت بالا',
                    ),
                    const SizedBox(width: 10),
                    buildModeOption(
                      mode: _StoryExportMode.video,
                      icon: Icons.movie_creation_outlined,
                      title: isEn ? 'Video' : 'ویدیو',
                      subtitle: isEn ? 'MP4 with audio' : 'MP4 همراه با صدا',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 10 Selectable Background Presets
          GlassContainer(
            solidColor: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isEn ? 'Story Backgrounds' : 'پس‌زمینه استوری',
                      style: AppTextStyles.titleMedium,
                    ),
                    Text(
                      '${_selectedPresetIndex + 1} / ${_storyPresets.length}',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 88,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _storyPresets.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, index) {
                      final item = _storyPresets[index];
                      final selected = index == _selectedPresetIndex;
                      return GestureDetector(
                        onTap: _isExporting
                            ? null
                            : () => _selectPreset(index),
                        child: SizedBox(
                          width: 62,
                          child: Column(
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                width: 54,
                                height: 64,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: item.colors,
                                  ),
                                  border: Border.all(
                                    color: selected
                                        ? AppColors.primary
                                        : Colors.white.withValues(alpha: 0.16),
                                    width: selected ? 2.4 : 1.0,
                                  ),
                                  boxShadow: selected
                                      ? [
                                          BoxShadow(
                                            color: item.accentColor.withValues(
                                              alpha: 0.45,
                                            ),
                                            blurRadius: 12,
                                          ),
                                        ]
                                      : const [],
                                ),
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: item.accentColor.withValues(
                                          alpha: 0.32,
                                        ),
                                        border: Border.all(
                                          color: item.accentColor.withValues(
                                            alpha: 0.8,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (selected)
                                      const Icon(
                                        Icons.check_rounded,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                isEn ? item.nameEn : item.nameFa,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.caption.copyWith(
                                  color: selected
                                      ? AppColors.primary
                                      : AppColors.textSecondary,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Custom Story Artwork
          GlassContainer(
            solidColor: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.image_outlined,
                      color: AppColors.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isEn ? 'Story Artwork' : 'تصویر استوری',
                        style: AppTextStyles.titleMedium,
                      ),
                    ),
                    if (_customArtworkBytes != null)
                      TextButton(
                        onPressed: _isPickingArtwork || _isExporting
                            ? null
                            : () => setState(() => _customArtworkBytes = null),
                        child: Text(
                          isEn ? 'Reset' : 'بازنشانی',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  isEn
                      ? 'Use the song cover or choose a photo from your gallery. This does not change the song file or library metadata.'
                      : 'از کاور آهنگ استفاده کنید یا تصویری از گالری انتخاب کنید. این تغییر روی فایل آهنگ یا اطلاعات کتابخانه اعمال نمی‌شود.',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _isPickingArtwork || _isExporting
                        ? null
                        : () => _pickStoryArtwork(isEn),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: _isPickingArtwork
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primary,
                            ),
                          )
                        : const Icon(Icons.photo_library_outlined, size: 18),
                    label: Text(
                      _customArtworkBytes == null
                          ? (isEn ? 'Choose from Gallery' : 'انتخاب از گالری')
                          : (isEn ? 'Replace Artwork' : 'تغییر تصویر'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Music Segment Timeline
          GlassContainer(
            solidColor: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.music_note_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isEn ? 'Music Segment' : 'بخش موسیقی',
                        style: AppTextStyles.titleMedium,
                      ),
                    ),
                    if (bounds.totalMs > 0)
                      Text(
                        '${TimeFormatter.formatMilliseconds(bounds.startMs)} – ${TimeFormatter.formatMilliseconds(bounds.endMs)}',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  isEn
                      ? (_exportMode == _StoryExportMode.video
                            ? 'Drag both handles or pick a clip length. Video exports this exact range with synchronized audio.'
                            : 'Drag both handles or pick a clip length to highlight the music range shown on your photo.')
                      : (_exportMode == _StoryExportMode.video
                            ? 'هر دو دستگیره را بکشید یا مدت کلیپ را انتخاب کنید. ویدیو دقیقاً همین بخش را همراه با صدای هم‌زمان خروجی می‌گیرد.'
                            : 'هر دو دستگیره را بکشید یا مدت کلیپ را انتخاب کنید تا بازه موسیقی روی عکس نمایش داده شود.'),
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      isEn ? 'Adjustment step' : 'گام جابه‌جایی',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final step in _timelineStepChoicesMs)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(start: 6),
                            child: Builder(
                              builder: (context) {
                                final selected = _timelineStepMs == step;
                                return ChoiceChip(
                                  label: Text(
                                    _timelineStepLabelForStep(step, isEn),
                                  ),
                                  selected: selected,
                                  showCheckmark: false,
                                  onSelected: _isExporting
                                      ? null
                                      : (_) => _selectTimelineStep(step),
                                  selectedColor: AppColors.primary.withValues(
                                    alpha: 0.22,
                                  ),
                                  backgroundColor: AppColors.surfaceElevated,
                                  side: BorderSide(
                                    color: selected
                                        ? AppColors.primary
                                        : AppColors.border,
                                  ),
                                  labelStyle: AppTextStyles.caption.copyWith(
                                    color: selected
                                        ? AppColors.primary
                                        : AppColors.textSecondary,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    fontSize: 11,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  isEn ? 'Clip length' : 'مدت کلیپ',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final duration in availableDurations)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: Builder(
                            builder: (context) {
                              final selected =
                                  ((bounds.endMs - bounds.startMs) - duration)
                                      .abs() <
                                  350;
                              return ChoiceChip(
                                label: Text(
                                  isEn
                                      ? '${duration ~/ 1000}s'
                                      : '${duration ~/ 1000} ثانیه',
                                ),
                                selected: selected,
                                showCheckmark: false,
                                onSelected:
                                    _isExporting || bounds.totalMs <= 0
                                    ? null
                                    : (_) => _setSegmentDuration(
                                        duration,
                                        bounds.totalMs,
                                      ),
                                selectedColor: AppColors.primary.withValues(
                                  alpha: 0.22,
                                ),
                                backgroundColor: AppColors.surfaceElevated,
                                side: BorderSide(
                                  color: selected
                                      ? AppColors.primary
                                      : AppColors.border,
                                ),
                                labelStyle: AppTextStyles.caption.copyWith(
                                  color: selected
                                      ? AppColors.primary
                                      : AppColors.textSecondary,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  fontSize: 11,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                visualDensity: VisualDensity.compact,
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                if (bounds.totalMs > 0)
                  Builder(
                    builder: (context) {
                      final sliderTheme = SliderTheme.of(context).copyWith(
                        activeTrackColor: AppColors.primary,
                        inactiveTrackColor: AppColors.border,
                        thumbColor: AppColors.primary,
                        overlayColor: AppColors.primary.withValues(alpha: 0.14),
                        trackHeight: 5,
                        rangeThumbShape: const RoundRangeSliderThumbShape(
                          enabledThumbRadius: 8,
                        ),
                      );
                      final isRtl =
                          Directionality.of(context) == TextDirection.rtl;
                      return SliderTheme(
                        data: sliderTheme,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            const trackInset = 24.0;
                            final sliderWidth = constraints.maxWidth;
                            final trackWidth = math.max(
                              1.0,
                              sliderWidth - trackInset * 2,
                            );
                            final startFraction =
                                (bounds.startMs / bounds.totalMs)
                                    .clamp(0.0, 1.0)
                                    .toDouble();
                            final endFraction =
                                (bounds.endMs / bounds.totalMs)
                                    .clamp(0.0, 1.0)
                                    .toDouble();
                            final startVisual = isRtl
                                ? 1.0 - startFraction
                                : startFraction;
                            final endVisual = isRtl
                                ? 1.0 - endFraction
                                : endFraction;
                            final startX =
                                trackInset + trackWidth * startVisual;
                            final endX = trackInset + trackWidth * endVisual;
                            final rangeLeft = math.min(startX, endX);
                            final rangeRight = math.max(startX, endX);
                            final selectionWidth = rangeRight - rangeLeft;
                            final minMiddleWidth = math.min(
                              8.0,
                              selectionWidth,
                            );
                            final handleZone = math.min(
                              24.0,
                              math.max(
                                0.0,
                                (selectionWidth - minMiddleWidth) / 2,
                              ),
                            );
                            final middleLeft = rangeLeft + handleZone;
                            final middleWidth = math.max(
                              0.0,
                              selectionWidth - handleZone * 2,
                            );
                            return Stack(
                              children: [
                                RangeSlider(
                                  values: RangeValues(
                                    bounds.startMs.toDouble(),
                                    bounds.endMs.toDouble(),
                                  ),
                                  min: 0.0,
                                  max: bounds.totalMs.toDouble(),
                                  onChangeStart: _isExporting
                                      ? null
                                      : _onTimelineDragStart,
                                  onChanged: _isExporting
                                      ? null
                                      : (values) => _updateTimelineRange(
                                          values,
                                          bounds.totalMs,
                                          maxDurationMs,
                                          bounds.startMs,
                                          bounds.endMs,
                                        ),
                                  onChangeEnd: _isExporting
                                      ? null
                                      : _onTimelineDragEnd,
                                ),
                                if (middleWidth > 0 && !_isExporting)
                                  Positioned(
                                    left: middleLeft,
                                    width: middleWidth,
                                    top: 0,
                                    bottom: 0,
                                    child: RawGestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      gestures:
                                          <Type, GestureRecognizerFactory>{
                                            LongPressGestureRecognizer:
                                                GestureRecognizerFactoryWithHandlers<
                                                  LongPressGestureRecognizer
                                                >(
                                                  () =>
                                                      LongPressGestureRecognizer(
                                                        duration:
                                                            const Duration(
                                                              milliseconds: 350,
                                                            ),
                                                      ),
                                                  (instance) {
                                                    instance
                                                      ..onLongPressStart =
                                                          (details) {
                                                            _startRangeMiddleDrag(
                                                              details,
                                                              bounds,
                                                              trackWidth,
                                                              isRtl,
                                                            );
                                                          }
                                                      ..onLongPressMoveUpdate =
                                                          _updateRangeMiddleDrag
                                                      ..onLongPressEnd =
                                                          _endRangeMiddleDrag
                                                      ..onLongPressCancel =
                                                          _cancelRangeMiddleDrag;
                                                  },
                                                ),
                                          },
                                      child: const SizedBox.expand(),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      );
                    },
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      isEn
                          ? 'Song duration is not available yet.'
                          : 'مدت آهنگ هنوز در دسترس نیست.',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isExporting || bounds.startMs <= 0
                            ? null
                            : () => _setSegmentStart(
                                bounds.startMs - _timelineStepMs,
                                bounds.maxStartMs,
                              ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          disabledForegroundColor: AppColors.textMuted,
                          side: const BorderSide(color: AppColors.border),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.remove_rounded, size: 16),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            isEn
                                ? 'Start −${_timelineStepLabel(isEn)}'
                                : 'شروع −${_timelineStepLabel(isEn)}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            _isExporting ||
                                bounds.maxStartMs <= 0 ||
                                bounds.startMs >= bounds.maxStartMs
                            ? null
                            : () => _setSegmentStart(
                                bounds.startMs + _timelineStepMs,
                                bounds.maxStartMs,
                              ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          disabledForegroundColor: AppColors.textMuted,
                          side: const BorderSide(color: AppColors.border),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            isEn
                                ? 'Start +${_timelineStepLabel(isEn)}'
                                : 'شروع +${_timelineStepLabel(isEn)}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEn ? 'Start' : 'شروع',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: 10,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              TimeFormatter.formatMilliseconds(bounds.startMs),
                              style: AppTextStyles.caption.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Text(
                              isEn ? 'Duration' : 'مدت',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: 10,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              TimeFormatter.formatMilliseconds(
                                bounds.endMs - bounds.startMs,
                              ),
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              isEn ? 'End' : 'پایان',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: 10,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              TimeFormatter.formatMilliseconds(bounds.endMs),
                              style: AppTextStyles.caption.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (bounds.totalMs > 0) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: Text(
                      isEn
                          ? 'Full song: ${TimeFormatter.formatMilliseconds(bounds.totalMs)}'
                          : 'کل آهنگ: ${TimeFormatter.formatMilliseconds(bounds.totalMs)}',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textMuted,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Editable Song Title & Artist Card
          GlassContainer(
            solidColor: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    Text(
                      isEn ? 'Song Details' : 'ویرایش مشخصات استوری',
                      style: AppTextStyles.titleMedium,
                    ),
                    TextButton.icon(
                      onPressed: _isSavingMetadata || _isExporting
                          ? null
                          : () => _saveMetadataToLibrary(song, isEn),
                      icon: _isSavingMetadata
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            )
                          : const Icon(
                              Icons.bookmark_added_outlined,
                              size: 16,
                              color: AppColors.primary,
                            ),
                      label: Text(
                        isEn ? 'Save to Library' : 'ذخیره در کتابخانه',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _titleController,
                  enabled: !_isExporting,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: isEn ? 'Song Title' : 'نام آهنگ',
                    labelStyle: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                    filled: true,
                    fillColor: AppColors.surfaceElevated.withValues(
                      alpha: 0.72,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.primary),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _artistController,
                  enabled: !_isExporting,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: isEn ? 'Artist Name' : 'نام خواننده',
                    labelStyle: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                    filled: true,
                    fillColor: AppColors.surfaceElevated.withValues(
                      alpha: 0.72,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: AppColors.primary),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isExporting || bounds.endMs <= bounds.startMs
                  ? null
                  : () => _exportAndShareStory(song, bounds, isEn),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.black,
                disabledBackgroundColor: AppColors.primary.withValues(
                  alpha: 0.45,
                ),
                disabledForegroundColor: Colors.black54,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
              icon: _isExporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.black,
                      ),
                    )
                  : SvgPicture.string(
                      _instagramIconSvg,
                      width: 20,
                      height: 20,
                      colorFilter: ColorFilter.mode(
                        bounds.endMs <= bounds.startMs
                            ? Colors.black54
                            : Colors.black,
                        BlendMode.srcIn,
                      ),
                    ),
              label: Text(
                _isExporting
                    ? (isEn
                          ? (_exportMode == _StoryExportMode.video
                                ? 'Creating Story Video…'
                                : 'Preparing Story Photo…')
                          : (_exportMode == _StoryExportMode.video
                                ? 'در حال ساخت ویدیوی استوری…'
                                : 'در حال آماده‌سازی عکس استوری…'))
                    : (isEn
                          ? (_exportMode == _StoryExportMode.video
                                ? (isWindowsDesktop
                                      ? 'Video Export Unavailable on Windows'
                                      : 'Export & Share Instagram Story Video')
                                : (isWindowsDesktop
                                      ? 'Save Story Photo (PNG)'
                                      : 'Export & Share Instagram Story Photo'))
                          : (_exportMode == _StoryExportMode.video
                                ? (isWindowsDesktop
                                      ? 'خروجی ویدیو در ویندوز در دسترس نیست'
                                      : 'ساخت و اشتراک‌گذاری ویدیوی استوری')
                                : (isWindowsDesktop
                                      ? 'ذخیره عکس استوری (PNG)'
                                      : 'ساخت و اشتراک‌گذاری عکس استوری'))),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed:
                  _isExporting ||
                      _isSavingToGallery ||
                      bounds.endMs <= bounds.startMs
                  ? null
                  : () => _saveStoryToGallery(song, bounds, isEn),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                disabledForegroundColor: AppColors.textMuted,
                backgroundColor: AppColors.surface,
                side: BorderSide(
                  color: AppColors.primary.withValues(alpha: 0.55),
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
              icon: _isSavingToGallery
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  : const Icon(Icons.download_rounded, size: 20),
              label: Text(
                _isSavingToGallery
                    ? (isEn
                          ? 'Saving to Gallery…'
                          : 'در حال ذخیره در گالری…')
                    : (isEn
                          ? (isWindowsDesktop ? 'Save As PNG…' : 'Save to Gallery')
                          : (isWindowsDesktop
                                ? 'ذخیره به‌صورت PNG…'
                                : 'ذخیره در گالری')),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ),
          if (_isExporting && _exportMode == _StoryExportMode.video) ...[
            const SizedBox(height: 12),
            GlassContainer(
              solidColor: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isEn
                              ? 'Rendering video on device…'
                              : 'در حال ساخت ویدیو روی دستگاه…',
                          style: AppTextStyles.caption.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        '${(_exportProgress * 100).round()}%',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: _exportProgress > 0
                          ? _exportProgress.clamp(0.0, 1.0).toDouble()
                          : null,
                      minHeight: 6,
                      backgroundColor: AppColors.border,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _cancelVideoRequested ? null : _cancelExport,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      disabledForegroundColor: AppColors.textMuted,
                      side: BorderSide(
                        color: AppColors.error.withValues(alpha: 0.5),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: _cancelVideoRequested
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.textMuted,
                            ),
                          )
                        : const Icon(Icons.close_rounded, size: 16),
                    label: Text(
                      _cancelVideoRequested
                          ? (isEn ? 'Cancelling…' : 'در حال لغو…')
                          : (isEn ? 'Cancel Video Export' : 'لغو ساخت ویدیو'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          isEn ? 'Story Studio' : 'استودیو استوری',
          style: AppTextStyles.titleLarge,
        ),
      ),
      body: SafeArea(
        child: responsive.useSplitDetailLayout
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: Padding(
                    padding: EdgeInsets.all(responsive.horizontalPadding),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 5,
                          child: SingleChildScrollView(
                            child: buildStoryPreview(
                              (((MediaQuery.sizeOf(context).height - 120) *
                                          9 /
                                          16)
                                      .clamp(240.0, 350.0))
                                  .toDouble(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 28),
                        Expanded(
                          flex: 6,
                          child: SingleChildScrollView(
                            child: buildControlsColumn(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  responsive.horizontalPadding,
                  8,
                  responsive.horizontalPadding,
                  28,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    buildStoryPreview(compact ? 260 : 340),
                    const SizedBox(height: 18),
                    buildControlsColumn(),
                  ],
                ),
              ),
      ),
    );
  }
}

class _StoryArtworkCanvas extends StatelessWidget {
  final SongModel song;
  final StoryBackgroundPreset preset;
  final Animation<double> animation;
  final TextEditingController titleListenable;
  final TextEditingController artistListenable;
  final Uint8List? customArtworkBytes;
  final int segmentStartMs;
  final int segmentEndMs;
  final int totalDurationMs;
  final bool isVideoMode;
  final ValueListenable<int> previewPositionListenable;
  final GlobalKey foregroundBoundaryKey;
  final GlobalKey timelineFooterKey;

  const _StoryArtworkCanvas({
    required this.song,
    required this.preset,
    required this.animation,
    required this.titleListenable,
    required this.artistListenable,
    required this.customArtworkBytes,
    required this.segmentStartMs,
    required this.segmentEndMs,
    required this.totalDurationMs,
    required this.isVideoMode,
    required this.previewPositionListenable,
    required this.foregroundBoundaryKey,
    required this.timelineFooterKey,
  });

  Widget _buildBackdrop(double w, double h, double t) {
    final angle = t * 2 * math.pi;
    final pulse = 0.5 + 0.5 * math.sin(angle * 2.0);
    final orbOffset1 = Offset(
      w * (0.50 + 0.34 * math.cos(angle)),
      h * (0.24 + 0.11 * math.sin(angle)),
    );
    final orbOffset2 = Offset(
      w * (0.50 + 0.36 * math.sin(angle + 0.9)),
      h * (0.58 + 0.16 * math.cos(angle + 0.4)),
    );
    final orbOffset3 = Offset(
      w * (0.50 + 0.28 * math.cos(angle * 2.0 + 1.4)),
      h * (0.80 + 0.08 * math.sin(angle * 2.0)),
    );

    return CustomPaint(
      painter: _StoryBackdropPainter(
        colors: preset.colors,
        accentColor: preset.accentColor,
        orb1: orbOffset1,
        orb2: orbOffset2,
        orb3: orbOffset3,
        pulse: pulse,
        phase: angle,
        isMinimalLines: preset.isMinimalLines,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final coverSize = (w * 0.68).clamp(132.0, 260.0).toDouble();
        final barWidth = coverSize * 0.65;
        final safePadding = EdgeInsets.fromLTRB(
          w * 0.08,
          h * 0.11,
          w * 0.08,
          h * 0.13,
        );

        return Stack(
          fit: StackFit.expand,
          children: [
            if (preset.isAnimated)
              AnimatedBuilder(
                animation: animation,
                builder: (context, _) => _buildBackdrop(w, h, animation.value),
              )
            else
              _buildBackdrop(w, h, 0.2),

            // Subtle dark vignette for crisp editorial typography contrast
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.28),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.42),
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
            ),

            // Stationary foreground composition (captured without background
            // and without the dynamic timeline for video export).
            RepaintBoundary(
              key: foregroundBoundaryKey,
              child: Padding(
                padding: safePadding,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.34),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipOval(
                            child: Image.asset(
                              'assets/app_icon.png',
                              width: 22,
                              height: 22,
                              fit: BoxFit.contain,
                            ),
                          ),
                          const SizedBox(width: 7),
                          const Text(
                            'SpotyFa',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Centerpiece high-res album artwork & editable title/artist
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: coverSize,
                          height: coverSize,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.2),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.55),
                                blurRadius: 28,
                                offset: const Offset(0, 14),
                              ),
                              BoxShadow(
                                color: preset.accentColor.withValues(
                                  alpha: 0.28,
                                ),
                                blurRadius: 34,
                                spreadRadius: -4,
                              ),
                            ],
                          ),
                          child: customArtworkBytes != null
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(21),
                                  child: Image(
                                    image: ResizeImage(
                                      MemoryImage(customArtworkBytes!),
                                      width: 1440,
                                      allowUpscaling: false,
                                    ),
                                    width: coverSize,
                                    height: coverSize,
                                    fit: BoxFit.cover,
                                    gaplessPlayback: true,
                                    filterQuality: FilterQuality.medium,
                                    errorBuilder: (_, __, ___) =>
                                        ArtworkCache.buildArtwork(
                                          song.audioId,
                                          uri: song.uri,
                                          title: song.title,
                                          artist: song.artist,
                                          size: coverSize,
                                          borderRadius: 21,
                                          quality: ArtworkQuality.highRes,
                                        ),
                                  ),
                                )
                              : ArtworkCache.buildArtwork(
                                  song.audioId,
                                  uri: song.uri,
                                  title: song.title,
                                  artist: song.artist,
                                  size: coverSize,
                                  borderRadius: 21,
                                  quality: ArtworkQuality.highRes,
                                ),
                        ),
                        const SizedBox(height: 20),

                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: titleListenable,
                          builder: (context, titleVal, _) {
                            return ValueListenableBuilder<TextEditingValue>(
                              valueListenable: artistListenable,
                              builder: (context, artistVal, _) {
                                final titleText = titleVal.text.trim().isEmpty
                                    ? song.title
                                    : titleVal.text.trim();
                                final artistText = artistVal.text.trim().isEmpty
                                    ? song.artist
                                    : artistVal.text.trim();
                                return Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 14,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.36),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.14,
                                      ),
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        titleText,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700,
                                          height: 1.25,
                                          shadows: [
                                            Shadow(
                                              color: Colors.black54,
                                              blurRadius: 8,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        artistText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: preset.accentColor,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ],
                    ),

                    // Invisible placeholder reserves exact footer space so the
                    // static foreground layout stays identical.
                    Visibility(
                      visible: false,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: _StoryTimelineFooter(
                        barWidth: barWidth,
                        isVideoMode: isVideoMode,
                        segmentStartMs: segmentStartMs,
                        segmentEndMs: segmentEndMs,
                        totalDurationMs: totalDurationMs,
                        accentColor: preset.accentColor,
                        fixedPositionMs: segmentStartMs,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Dynamic timeline/time overlay lives outside the foreground
            // capture boundary so exported video frames can update it.
            Positioned.fill(
              child: IgnorePointer(
                child: Padding(
                  padding: safePadding,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: KeyedSubtree(
                      key: timelineFooterKey,
                      child: _StoryTimelineFooter(
                        barWidth: barWidth,
                        isVideoMode: isVideoMode,
                        segmentStartMs: segmentStartMs,
                        segmentEndMs: segmentEndMs,
                        totalDurationMs: totalDurationMs,
                        accentColor: preset.accentColor,
                        positionListenable: previewPositionListenable,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StoryTimelineFooter extends StatelessWidget {
  final double barWidth;
  final bool isVideoMode;
  final int segmentStartMs;
  final int segmentEndMs;
  final int totalDurationMs;
  final Color accentColor;
  final ValueListenable<int>? positionListenable;
  final int? fixedPositionMs;

  const _StoryTimelineFooter({
    required this.barWidth,
    required this.isVideoMode,
    required this.segmentStartMs,
    required this.segmentEndMs,
    required this.totalDurationMs,
    required this.accentColor,
    this.positionListenable,
    this.fixedPositionMs,
  });

  Widget _buildTrack(
    int startMs,
    int endMs,
    int currentMs, {
    required bool showPlayhead,
  }) {
    final total = totalDurationMs;
    final startFactor = total > 0
        ? (startMs / total).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final endFactor = total > 0
        ? (endMs / total).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final currentFactor = total > 0
        ? (currentMs / total).clamp(0.0, 1.0).toDouble()
        : 0.0;
    return SizedBox(
      width: barWidth,
      height: 4,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final trackWidth = constraints.maxWidth;
          final left = trackWidth * startFactor;
          final width = (trackWidth * (endFactor - startFactor))
              .clamp(0.0, math.max(0.0, trackWidth - left))
              .toDouble();
          final playheadLeft = (trackWidth * currentFactor - 1.0)
              .clamp(0.0, math.max(0.0, trackWidth - 2.0))
              .toDouble();
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.22),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              if (width > 0)
                Positioned(
                  left: left,
                  top: 0,
                  bottom: 0,
                  width: width,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              if (showPlayhead && total > 0)
                Positioned(
                  left: playheadLeft,
                  top: -2,
                  bottom: -2,
                  width: 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildText(String value) {
    return Text(
      value,
      maxLines: 1,
      softWrap: false,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.82),
        fontSize: 10,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
      ),
    );
  }

  Widget _buildPhotoFooter() {
    return SizedBox(
      width: barWidth,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildTrack(
            segmentStartMs,
            segmentEndMs,
            segmentStartMs,
            showPlayhead: false,
          ),
          if (totalDurationMs > 0) ...[
            const SizedBox(height: 6),
            _buildText(
              '${TimeFormatter.formatMilliseconds(segmentStartMs)} – ${TimeFormatter.formatMilliseconds(segmentEndMs)}',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVideoFooter(int rawPositionMs) {
    final endMs = math.max(segmentStartMs, segmentEndMs);
    final currentMs = rawPositionMs
        .clamp(segmentStartMs, endMs)
        .toInt();
    return SizedBox(
      width: barWidth,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildTrack(
            segmentStartMs,
            segmentEndMs,
            currentMs,
            showPlayhead: totalDurationMs > 0,
          ),
          if (totalDurationMs > 0) ...[
            const SizedBox(height: 6),
            _buildText(TimeFormatter.formatMilliseconds(currentMs)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!isVideoMode) return _buildPhotoFooter();
    final listenable = positionListenable;
    if (listenable == null) {
      return _buildVideoFooter(fixedPositionMs ?? segmentStartMs);
    }
    return ValueListenableBuilder<int>(
      valueListenable: listenable,
      builder: (context, positionMs, _) => _buildVideoFooter(positionMs),
    );
  }
}

class _StoryBackdropPainter extends CustomPainter {
  final List<Color> colors;
  final Color accentColor;
  final Offset orb1;
  final Offset orb2;
  final Offset orb3;
  final double pulse;
  final double phase;
  final bool isMinimalLines;

  _StoryBackdropPainter({
    required this.colors,
    required this.accentColor,
    required this.orb1,
    required this.orb2,
    required this.orb3,
    required this.pulse,
    required this.phase,
    required this.isMinimalLines,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final drift = 0.25 * math.sin(phase);
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-1.0 + drift, -1.0),
        end: Alignment(1.0 - drift, 1.0),
        colors: colors,
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    final radius1 = size.width * (0.86 + 0.10 * pulse);
    final glow1 = Paint()
      ..shader = RadialGradient(
        colors: [
          accentColor.withValues(alpha: isMinimalLines ? 0.16 : 0.62),
          accentColor.withValues(alpha: isMinimalLines ? 0.06 : 0.24),
          accentColor.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: orb1, radius: radius1));
    canvas.drawCircle(orb1, radius1, glow1);

    final secondary = Color.lerp(colors[1], accentColor, 0.35) ?? colors[1];
    final radius2 = size.width * (0.78 + 0.12 * (1.0 - pulse));
    final glow2 = Paint()
      ..shader = RadialGradient(
        colors: [
          secondary.withValues(alpha: isMinimalLines ? 0.14 : 0.62),
          secondary.withValues(alpha: isMinimalLines ? 0.05 : 0.22),
          secondary.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(Rect.fromCircle(center: orb2, radius: radius2));
    canvas.drawCircle(orb2, radius2, glow2);

    final tertiary =
        Color.lerp(colors[2], accentColor, 0.55) ?? colors[2];
    final radius3 = size.width * (0.54 + 0.06 * pulse);
    final glow3 = Paint()
      ..shader = RadialGradient(
        colors: [
          tertiary.withValues(alpha: isMinimalLines ? 0.12 : 0.46),
          tertiary.withValues(alpha: isMinimalLines ? 0.04 : 0.16),
          tertiary.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(Rect.fromCircle(center: orb3, radius: radius3));
    canvas.drawCircle(orb3, radius3, glow3);

    if (!isMinimalLines) {
      final particlePaint = Paint();
      for (var i = 0; i < 12; i++) {
        final baseX = ((i * 37 + 13) % 100) / 100.0;
        final baseY = ((i * 53 + 29) % 100) / 100.0;
        final driftProgress = (phase / (2 * math.pi) + i * 0.11) % 1.0;
        final x =
            size.width * (baseX + 0.045 * math.sin(phase + i * 0.8));
        final rawY = (baseY - driftProgress * 0.40) % 1.0;
        final normalizedY = rawY < 0 ? rawY + 1.0 : rawY;
        final y = size.height * normalizedY;
        particlePaint.color = accentColor.withValues(
          alpha: 0.14 + 0.20 * ((i % 3) / 2),
        );
        canvas.drawCircle(
          Offset(x, y),
          1.4 + (i % 3) * 0.8,
          particlePaint,
        );
      }
    }

    if (isMinimalLines) {
      final linePaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.05)
        ..strokeWidth = 1.0;
      for (double i = -size.height; i < size.width + size.height; i += 28) {
        canvas.drawLine(
          Offset(i, 0),
          Offset(i - size.height * 0.35, size.height),
          linePaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StoryBackdropPainter oldDelegate) {
    return oldDelegate.orb1 != orb1 ||
        oldDelegate.orb2 != orb2 ||
        oldDelegate.orb3 != orb3 ||
        oldDelegate.pulse != pulse ||
        oldDelegate.phase != phase ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.colors != colors ||
        oldDelegate.isMinimalLines != isMinimalLines;
  }
}
