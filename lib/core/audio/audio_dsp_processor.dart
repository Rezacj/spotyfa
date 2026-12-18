import 'dart:math' as math;

class DspProcessingResult {
  /// Effective gain in dB for the 5 canonical bands: [60Hz, 230Hz, 910Hz, 3.6kHz, 14kHz].
  final List<double> effectiveBandsDb;

  /// Safe non-negative vocal presence gain for AndroidLoudnessEnhancer (0.0 to 1.5 dB),
  /// only applied when cumulative EQ + Bass peak has safe digital headroom.
  final double loudnessCompensationDb;

  const DspProcessingResult({
    required this.effectiveBandsDb,
    required this.loudnessCompensationDb,
  });
}

class AudioDspProcessor {
  static const int bandCount = 5;
  static const double minGainDb = -12.0;
  static const double maxGainDb = 12.0;

  /// Computes a calibrated 5-band DSP curve combining:
  /// 1. User 5-band graphic equalizer
  /// 2. Bidirectional Bass Adjustment (-12 dB to +12 dB, ON/OFF)
  /// 3. Vocal Clarity Enhancement (0.0 to 1.0, ON/OFF)
  ///
  /// Uses a masking-reduction + presence-contour curve for Vocal Clarity,
  /// static soft-knee curve saturation to prevent stacked gains from spiking,
  /// and uniform band-offset headroom attenuation when combined peak boosts
  /// exceed +6.0 dB so Android hardware Equalizer stages avoid digital clipping.
  static DspProcessingResult compute({
    required List<double> userBandsDb,
    required bool eqEnabled,
    required bool bassEnabled,
    required double bassLevelDb,
    required bool vocalClarityEnabled,
    required double vocalClarityLevel,
    double hardwareMinDb = -15.0,
    double hardwareMaxDb = 15.0,
  }) {
    final normalizedUser = List<double>.generate(
      bandCount,
      (i) => i < userBandsDb.length
          ? userBandsDb[i].clamp(minGainDb, maxGainDb)
          : 0.0,
    );

    final clampedBass = bassEnabled
        ? bassLevelDb.clamp(minGainDb, maxGainDb)
        : 0.0;
    final clampedVocal = vocalClarityEnabled
        ? vocalClarityLevel.clamp(0.0, 1.0)
        : 0.0;

    // Low-shelf bass contour across [60Hz, 230Hz, 910Hz, 3.6kHz, 14kHz].
    // Slightly trims 910Hz when boosting positive bass to reduce low-mid bloom.
    final bassWeights = <double>[
      1.00,
      0.58,
      clampedBass > 0 ? -0.08 : 0.0,
      0.0,
      0.0,
    ];

    // Vocal clarity DSP curve:
    // - Trims sub-bass rumble (60Hz) and low-mid mud (230Hz) to unmask voice
    // - Enhances vocal fundamental/body (910Hz) and presence/consonants (3.6kHz)
    // - Adds subtle air (14kHz) without harsh sibilance
    const vocalCurveMaxDb = <double>[-1.8, -2.4, 3.2, 4.8, 1.2];

    final rawCombined = List<double>.generate(bandCount, (i) {
      final eqPart = eqEnabled ? normalizedUser[i] : 0.0;
      final bassPart = bassWeights[i] * clampedBass;
      final vocalPart = vocalCurveMaxDb[i] * clampedVocal;
      return eqPart + bassPart + vocalPart;
    });

    final effectiveMin = math.max(hardwareMinDb, -15.0);
    final effectiveMax = math.min(hardwareMaxDb, 15.0);

    // Static soft-knee gain curve saturation prevents stacked EQ + Bass + Vocal
    // boosts from summing excessively on individual frequency bands.
    final saturatedBands = rawCombined.map((gain) {
      return _softSaturateGain(gain, kneeStartDb: 12.0);
    }).toList();

    // Anti-clipping headroom attenuation:
    // When cumulative boosts exceed +6.0 dB, shift all equalizer bands down
    // uniformly so relative tonal balance stays intact without mixer clipping.
    final peakBoost = saturatedBands.fold<double>(
      0.0,
      (prev, val) => val > prev ? val : prev,
    );
    final headroomCutDb = peakBoost > 6.0
        ? ((peakBoost - 6.0) * 0.45).clamp(0.0, 4.5)
        : 0.0;

    final effectiveBands = saturatedBands
        .map((g) => (g - headroomCutDb).clamp(effectiveMin, effectiveMax))
        .toList();

    // Only apply gentle positive LoudnessEnhancer vocal presence lift when the
    // overall EQ curve stays well within safe digital headroom.
    double loudnessLiftDb = 0.0;
    if (vocalClarityEnabled && clampedVocal > 0 && peakBoost <= 6.0) {
      loudnessLiftDb = (1.5 * clampedVocal).clamp(0.0, 1.5);
    }

    return DspProcessingResult(
      effectiveBandsDb: effectiveBands,
      loudnessCompensationDb: loudnessLiftDb,
    );
  }

  /// Smoothly compresses extreme summed band gains above [kneeStartDb] dB
  /// so stacked EQ + Bass + Vocal boosts remain musical without hard clipping.
  static double _softSaturateGain(double value, {required double kneeStartDb}) {
    if (value.abs() <= kneeStartDb) return value;
    final sign = value < 0 ? -1.0 : 1.0;
    final excess = value.abs() - kneeStartDb;
    // Asymptotic curve up to kneeStartDb + 3.0 dB
    final compressed = kneeStartDb + 3.0 * (excess / (excess + 3.0));
    return sign * compressed;
  }

  /// Maps a 5-band canonical DSP curve onto arbitrary hardware equalizer band
  /// center frequencies (in Hz) exposed by Android AudioEffect Equalizer.
  static double interpolateGainForFrequencyHz(
    double centerFreqHz,
    List<double> canonicalBandsDb,
  ) {
    const canonicalFreqsHz = [60.0, 230.0, 910.0, 3600.0, 14000.0];
    final freqHz = centerFreqHz.clamp(20.0, 20000.0);

    if (freqHz <= canonicalFreqsHz.first) {
      return canonicalBandsDb.first;
    }
    if (freqHz >= canonicalFreqsHz.last) {
      return canonicalBandsDb.last;
    }

    for (var i = 0; i < canonicalFreqsHz.length - 1; i++) {
      final f0 = canonicalFreqsHz[i];
      final f1 = canonicalFreqsHz[i + 1];
      if (freqHz >= f0 && freqHz <= f1) {
        final logPos =
            (math.log(freqHz) - math.log(f0)) / (math.log(f1) - math.log(f0));
        return canonicalBandsDb[i] +
            (canonicalBandsDb[i + 1] - canonicalBandsDb[i]) * logPos;
      }
    }
    return 0.0;
  }
}
