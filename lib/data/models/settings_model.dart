class SettingsModel {
  final bool onboardingCompleted;
  final bool permissionGranted;
  final String userName;
  final bool glassEffectEnabled;
  final String localeCode;
  final int? sleepTimerMinutes;
  final String? musicFolderPath;

  // Equalizer & DSP settings
  final bool eqEnabled;
  final String eqPreset;
  final List<double> eqBands;
  final bool bassEnabled;
  final double bassLevel;
  final bool vocalClarityEnabled;
  final double vocalClarityLevel;

  // Playback preferences
  final bool shuffleEnabled;
  final int loopModeIndex;
  final double playbackVolume;

  const SettingsModel({
    this.onboardingCompleted = false,
    this.permissionGranted = false,
    this.userName = '',
    this.glassEffectEnabled = false,
    this.localeCode = 'fa',
    this.sleepTimerMinutes,
    this.musicFolderPath,
    this.eqEnabled = true,
    this.eqPreset = 'flat',
    this.eqBands = const [0.0, 0.0, 0.0, 0.0, 0.0],
    this.bassEnabled = false,
    this.bassLevel = 0.0,
    this.vocalClarityEnabled = false,
    this.vocalClarityLevel = 0.65,
    this.shuffleEnabled = false,
    this.loopModeIndex = 0,
    this.playbackVolume = 1.0,
  });

  SettingsModel copyWith({
    bool? onboardingCompleted,
    bool? permissionGranted,
    String? userName,
    bool? glassEffectEnabled,
    String? localeCode,
    int? sleepTimerMinutes,
    bool clearSleepTimer = false,
    String? musicFolderPath,
    bool clearMusicFolderPath = false,
    bool? eqEnabled,
    String? eqPreset,
    List<double>? eqBands,
    bool? bassEnabled,
    double? bassLevel,
    bool? vocalClarityEnabled,
    double? vocalClarityLevel,
    bool? shuffleEnabled,
    int? loopModeIndex,
    double? playbackVolume,
  }) {
    return SettingsModel(
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      permissionGranted: permissionGranted ?? this.permissionGranted,
      userName: userName ?? this.userName,
      glassEffectEnabled: glassEffectEnabled ?? this.glassEffectEnabled,
      localeCode: localeCode ?? this.localeCode,
      sleepTimerMinutes: clearSleepTimer
          ? null
          : (sleepTimerMinutes ?? this.sleepTimerMinutes),
      musicFolderPath: clearMusicFolderPath
          ? null
          : (musicFolderPath ?? this.musicFolderPath),
      eqEnabled: eqEnabled ?? this.eqEnabled,
      eqPreset: eqPreset ?? this.eqPreset,
      eqBands: eqBands ?? List<double>.from(this.eqBands),
      bassEnabled: bassEnabled ?? this.bassEnabled,
      bassLevel: bassLevel ?? this.bassLevel,
      vocalClarityEnabled: vocalClarityEnabled ?? this.vocalClarityEnabled,
      vocalClarityLevel: vocalClarityLevel ?? this.vocalClarityLevel,
      shuffleEnabled: shuffleEnabled ?? this.shuffleEnabled,
      loopModeIndex: loopModeIndex ?? this.loopModeIndex,
      playbackVolume: playbackVolume ?? this.playbackVolume,
    );
  }
}
