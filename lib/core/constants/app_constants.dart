class EqualizerPresetData {
  final String id;
  final String titleFa;
  final String titleEn;
  final List<double> bands;

  const EqualizerPresetData({
    required this.id,
    required this.titleFa,
    required this.titleEn,
    required this.bands,
  });
}

class AppConstants {
  static const String appName = 'SpotyFa';
  static const String appVersion = '1.0.0';

  static const String prefOnboardingCompleted = 'onboarding_completed';
  static const String prefPermissionGranted = 'permission_granted';
  static const String prefUserName = 'user_name';
  static const String prefGlassEffect = 'glass_effect_enabled';
  static const String prefLocaleCode = 'locale_code';
  static const String prefLastPlayedSongId = 'last_played_song_id';
  static const String prefLastPlayedPositionMs = 'last_played_position_ms';
  static const String prefLastScanTimestamp = 'last_scan_timestamp';
  static const String prefMusicFolderPath = 'music_folder_path';
  static const String prefShuffleEnabled = 'shuffle_enabled';
  static const String prefLoopMode = 'loop_mode';
  static const String prefPlaybackVolume = 'playback_volume';

  static const String prefEqEnabled = 'eq_enabled';
  static const String prefEqPreset = 'eq_preset';
  static const String prefEqBands = 'eq_bands';
  static const String prefBassEnabled = 'bass_enabled';
  static const String prefBassLevel = 'bass_level';
  static const String prefVocalClarityEnabled = 'vocal_clarity_enabled';
  static const String prefVocalClarityLevel = 'vocal_clarity_level';

  static const List<String> supportedExtensions = [
    'mp3',
    'wav',
    'flac',
    'm4a',
    'ogg',
    'aac',
    'opus',
  ];

  static const List<int> eqBandFrequenciesHz = [60, 230, 910, 3600, 14000];
  static const List<String> eqBandLabels = [
    '60 Hz',
    '230 Hz',
    '910 Hz',
    '3.6 kHz',
    '14 kHz',
  ];

  static const List<EqualizerPresetData> equalizerPresets = [
    EqualizerPresetData(
      id: 'flat',
      titleFa: 'نرمال',
      titleEn: 'Flat',
      bands: [0, 0, 0, 0, 0],
    ),
    EqualizerPresetData(
      id: 'bass',
      titleFa: 'تقویت بیس',
      titleEn: 'Bass Boost',
      bands: [6.5, 4.5, 0.0, -1.0, -1.5],
    ),
    EqualizerPresetData(
      id: 'acoustic',
      titleFa: 'آکوستیک و سنتی',
      titleEn: 'Acoustic',
      bands: [2.0, 3.5, 5.5, 3.0, 1.5],
    ),
    EqualizerPresetData(
      id: 'vocal',
      titleFa: 'صدای خواننده',
      titleEn: 'Vocal',
      bands: [-2.0, -1.0, 4.5, 5.5, 1.5],
    ),
    EqualizerPresetData(
      id: 'rock',
      titleFa: 'راک',
      titleEn: 'Rock',
      bands: [5.5, 3.0, -1.0, 3.5, 5.5],
    ),
    EqualizerPresetData(
      id: 'electronic',
      titleFa: 'الکترونیک',
      titleEn: 'Electronic',
      bands: [5.0, 4.0, 1.0, 3.0, 5.0],
    ),
  ];
}
