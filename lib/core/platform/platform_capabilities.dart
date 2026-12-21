import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

/// Platform capability flags used to keep the Windows desktop edition isolated
/// from the existing Android experience.
bool get isWindowsDesktop => !kIsWeb && Platform.isWindows;

bool get isAndroidMobile => !kIsWeb && Platform.isAndroid;

/// Audio formats advertised and scanned by the Windows desktop library.
///
/// The built-in Windows playback backend uses the Windows MCI / winmm stack,
/// which reliably supports MP3 and WAV without extra native dependencies.
const List<String> windowsSupportedAudioExtensions = ['mp3', 'wav'];
