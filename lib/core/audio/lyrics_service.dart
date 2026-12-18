import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:spotyfa/data/models/song_model.dart';

class LyricLine {
  final Duration? timestamp;
  final String text;

  const LyricLine({required this.text, this.timestamp});
}

class SongLyrics {
  final List<LyricLine> lines;
  final String rawText;
  final bool isSynced;

  const SongLyrics({
    required this.lines,
    required this.rawText,
    this.isSynced = false,
  });

  bool get isEmpty => lines.isEmpty || rawText.trim().isEmpty;

  /// Returns index of active line for [position] when [isSynced] is true.
  int activeLineIndex(Duration position) {
    if (!isSynced || lines.isEmpty) return -1;
    var active = -1;
    for (var i = 0; i < lines.length; i++) {
      final ts = lines[i].timestamp;
      if (ts == null) continue;
      if (ts <= position) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }
}

/// Service for offline lyrics lookup and parsing.
///
/// Checks:
/// 1. Sidecar `.lrc` / `.txt` files stored alongside local audio tracks.
/// 2. App-managed offline lyrics directory (`<appDocs>/lyrics/<audioId>.lrc|txt`).
/// 3. Embedded ID3v2 `USLT` (unsynchronized) / `SYLT` (synchronized) frames in MP3 files.
///
/// Returns `null` whenever lyrics are missing, empty, or whitespace-only.
class LyricsService {
  static final RegExp _lrcTagRegex = RegExp(
    r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]',
  );
  static final RegExp _lrcMetadataRegex = RegExp(
    r'^\[(ti|ar|al|au|by|offset|re|ve|length):.*\]$',
    caseSensitive: false,
  );

  final Map<String, SongLyrics?> _memoryCache = {};
  final Future<Directory?> Function()? _lyricsDirProvider;

  LyricsService({Future<Directory?> Function()? lyricsDirProvider})
    : _lyricsDirProvider = lyricsDirProvider;

  Future<SongLyrics?> loadLyricsForSong(SongModel song) async {
    final cacheKey = '${song.audioId}_${song.uri}';
    if (_memoryCache.containsKey(cacheKey)) {
      return _memoryCache[cacheKey];
    }

    SongLyrics? resolved;

    // 1. Check sidecar .lrc / .txt next to local file:// audio track
    final audioFile = _resolveLocalFile(song.uri);
    if (audioFile != null && audioFile.existsSync()) {
      final stem = p.withoutExtension(audioFile.path);
      for (final ext in const ['.lrc', '.txt']) {
        final sidecar = File('$stem$ext');
        if (sidecar.existsSync()) {
          resolved = await _readAndParseLyricsFile(sidecar);
          if (resolved != null) break;
        }
      }
    }

    // 2. Check app-managed offline lyrics folder
    if (resolved == null) {
      final managedDir = await _getLyricsDir();
      if (managedDir != null && managedDir.existsSync()) {
        for (final ext in const ['.lrc', '.txt']) {
          final managed = File(p.join(managedDir.path, '${song.audioId}$ext'));
          if (managed.existsSync()) {
            resolved = await _readAndParseLyricsFile(managed);
            if (resolved != null) break;
          }
        }
      }
    }

    // 3. Check embedded ID3v2 USLT / SYLT frames inside local MP3
    if (resolved == null && audioFile != null && audioFile.existsSync()) {
      resolved = await _extractId3Lyrics(audioFile);
    }

    if (_memoryCache.length >= 60) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
    _memoryCache[cacheKey] = resolved;
    return resolved;
  }

  void clearCacheForSong(SongModel song) {
    _memoryCache.remove('${song.audioId}_${song.uri}');
  }

  Future<Directory?> _getLyricsDir() async {
    if (_lyricsDirProvider != null) {
      return await _lyricsDirProvider();
    }
    try {
      final docs = await getApplicationDocumentsDirectory();
      return Directory(p.join(docs.path, 'lyrics'));
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  File? _resolveLocalFile(String rawUri) {
    if (rawUri.trim().isEmpty) return null;
    try {
      final parsed = Uri.tryParse(rawUri);
      if (parsed != null && parsed.scheme == 'file') {
        return File.fromUri(parsed);
      }
      if (parsed == null || parsed.scheme.isEmpty) {
        return File(rawUri);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<SongLyrics?> _readAndParseLyricsFile(File file) async {
    try {
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final text = _decodeTextWithBomFallback(bytes);
      return parseLyricsText(text);
    } catch (_) {
      return null;
    }
  }

  /// Parses raw plain-text or LRC lyrics string.
  /// Returns `null` when input is empty or whitespace-only.
  static SongLyrics? parseLyricsText(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final rawLines = trimmed.split(RegExp(r'\r?\n'));
    final syncedLines = <LyricLine>[];
    final plainLines = <LyricLine>[];

    for (final rawLine in rawLines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (_lrcMetadataRegex.hasMatch(line)) continue;

      final matches = _lrcTagRegex.allMatches(line).toList();
      if (matches.isNotEmpty) {
        final content = line.replaceAll(_lrcTagRegex, '').trim();
        if (content.isEmpty) continue;
        for (final match in matches) {
          final mins = int.tryParse(match.group(1) ?? '0') ?? 0;
          final secs = int.tryParse(match.group(2) ?? '0') ?? 0;
          final fracStr = match.group(3) ?? '0';
          final ms = fracStr.length <= 2
              ? (int.tryParse(fracStr) ?? 0) * 10
              : (int.tryParse(fracStr.substring(0, 3)) ?? 0);
          syncedLines.add(
            LyricLine(
              timestamp: Duration(
                minutes: mins,
                seconds: secs,
                milliseconds: ms,
              ),
              text: content,
            ),
          );
        }
      } else {
        plainLines.add(LyricLine(text: line));
      }
    }

    if (syncedLines.isNotEmpty) {
      syncedLines.sort(
        (a, b) => (a.timestamp ?? Duration.zero).compareTo(
          b.timestamp ?? Duration.zero,
        ),
      );
      final normalizedRaw = syncedLines.map((l) => l.text).join('\n');
      return SongLyrics(
        lines: syncedLines,
        rawText: normalizedRaw,
        isSynced: true,
      );
    }

    if (plainLines.isEmpty) return null;
    return SongLyrics(
      lines: plainLines,
      rawText: plainLines.map((l) => l.text).join('\n'),
      isSynced: false,
    );
  }

  Future<SongLyrics?> _extractId3Lyrics(File file) async {
    try {
      final raf = await file.open(mode: FileMode.read);
      try {
        final header = await raf.read(10);
        if (header.length < 10 ||
            header[0] != 0x49 ||
            header[1] != 0x44 ||
            header[2] != 0x33) {
          return null;
        }
        final majorVersion = header[3];
        if (majorVersion < 3 || majorVersion > 4) return null;
        final flags = header[5];

        final tagSize =
            ((header[6] & 0x7f) << 21) |
            ((header[7] & 0x7f) << 14) |
            ((header[8] & 0x7f) << 7) |
            (header[9] & 0x7f);
        if (tagSize <= 0 || tagSize > 4 * 1024 * 1024) return null;

        final tagBytes = await raf.read(tagSize);
        if (tagBytes.length < 10) return null;

        var offset = 0;
        if ((flags & 0x40) != 0 && tagBytes.length >= 4) {
          final extSize = majorVersion == 4
              ? (((tagBytes[0] & 0x7f) << 21) |
                    ((tagBytes[1] & 0x7f) << 14) |
                    ((tagBytes[2] & 0x7f) << 7) |
                    (tagBytes[3] & 0x7f))
              : ((tagBytes[0] << 24) |
                    (tagBytes[1] << 16) |
                    (tagBytes[2] << 8) |
                    tagBytes[3]);
          if (extSize > 0 && extSize < tagBytes.length) {
            offset += majorVersion == 4 ? extSize : (extSize + 4);
          }
        }

        while (offset + 10 <= tagBytes.length) {
          final frameId = String.fromCharCodes(
            tagBytes.sublist(offset, offset + 4),
          );
          if (frameId.codeUnits.every((c) => c == 0)) break;

          final int frameSize = majorVersion == 4
              ? (((tagBytes[offset + 4] & 0x7f) << 21) |
                    ((tagBytes[offset + 5] & 0x7f) << 14) |
                    ((tagBytes[offset + 6] & 0x7f) << 7) |
                    (tagBytes[offset + 7] & 0x7f))
              : ((tagBytes[offset + 4] << 24) |
                    (tagBytes[offset + 5] << 16) |
                    (tagBytes[offset + 6] << 8) |
                    tagBytes[offset + 7]);

          offset += 10;
          if (frameSize <= 0 || offset + frameSize > tagBytes.length) break;

          if (frameId == 'USLT') {
            final parsedText = _parseUsltPayload(
              tagBytes.sublist(offset, offset + frameSize),
            );
            final parsed = parseLyricsText(parsedText);
            if (parsed != null) return parsed;
          } else if (frameId == 'SYLT') {
            final parsedSylt = _parseSyltPayload(
              tagBytes.sublist(offset, offset + frameSize),
            );
            if (parsedSylt != null) return parsedSylt;
          }
          offset += frameSize;
        }
      } finally {
        await raf.close();
      }
    } catch (_) {}
    return null;
  }

  String? _parseUsltPayload(Uint8List payload) {
    // Frame format: [encoding (1)] [language (3)] [descriptor (null-terminated)] [lyrics]
    if (payload.length < 6) return null;
    final encoding = payload[0];
    var i = 4; // skip encoding + 3-byte ISO-639-2 language

    if (encoding == 1 || encoding == 2) {
      while (i + 1 < payload.length &&
          !(payload[i] == 0 && payload[i + 1] == 0)) {
        i += 2;
      }
      i += 2;
    } else {
      while (i < payload.length && payload[i] != 0) {
        i++;
      }
      i++;
    }
    if (i >= payload.length) return null;
    return _decodeId3String(payload.sublist(i), encoding);
  }

  SongLyrics? _parseSyltPayload(Uint8List payload) {
    // Format: [encoding (1)] [lang (3)] [timestamp format (1)] [content type (1)] [desc (term)] [entries...]
    if (payload.length < 10) return null;
    final encoding = payload[0];
    final tsFormat = payload[4]; // 2 = milliseconds
    var i = 6;
    if (encoding == 1 || encoding == 2) {
      while (i + 1 < payload.length &&
          !(payload[i] == 0 && payload[i + 1] == 0)) {
        i += 2;
      }
      i += 2;
    } else {
      while (i < payload.length && payload[i] != 0) {
        i++;
      }
      i++;
    }
    if (i >= payload.length) return null;

    final entries = <LyricLine>[];
    while (i < payload.length) {
      final start = i;
      if (encoding == 1 || encoding == 2) {
        while (i + 1 < payload.length &&
            !(payload[i] == 0 && payload[i + 1] == 0)) {
          i += 2;
        }
        final textBytes = payload.sublist(start, i);
        i += 2;
        if (i + 4 > payload.length) break;
        final tsVal =
            (payload[i] << 24) |
            (payload[i + 1] << 16) |
            (payload[i + 2] << 8) |
            payload[i + 3];
        i += 4;
        final line = _decodeId3String(textBytes, encoding).trim();
        if (line.isNotEmpty) {
          entries.add(
            LyricLine(
              text: line,
              timestamp: tsFormat == 2 ? Duration(milliseconds: tsVal) : null,
            ),
          );
        }
      } else {
        while (i < payload.length && payload[i] != 0) {
          i++;
        }
        final textBytes = payload.sublist(start, i);
        i += 1;
        if (i + 4 > payload.length) break;
        final tsVal =
            (payload[i] << 24) |
            (payload[i + 1] << 16) |
            (payload[i + 2] << 8) |
            payload[i + 3];
        i += 4;
        final line = _decodeId3String(textBytes, encoding).trim();
        if (line.isNotEmpty) {
          entries.add(
            LyricLine(
              text: line,
              timestamp: tsFormat == 2 ? Duration(milliseconds: tsVal) : null,
            ),
          );
        }
      }
    }

    if (entries.isEmpty) return null;
    final hasSynced = entries.any((e) => e.timestamp != null);
    return SongLyrics(
      lines: entries,
      rawText: entries.map((e) => e.text).join('\n'),
      isSynced: hasSynced,
    );
  }

  static String _decodeId3String(Uint8List bytes, int encoding) {
    if (bytes.isEmpty) return '';
    switch (encoding) {
      case 0: // ISO-8859-1 (also guard UTF-8 fallback if multi-byte)
        return utf8.decode(bytes, allowMalformed: true);
      case 1: // UTF-16 with BOM
        return _decodeUtf16WithBom(bytes);
      case 2: // UTF-16BE without BOM
        return _decodeUtf16Be(bytes);
      case 3: // UTF-8
      default:
        return utf8.decode(bytes, allowMalformed: true);
    }
  }

  static String _decodeTextWithBomFallback(Uint8List bytes) {
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16Le(bytes.sublist(2));
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16Be(bytes.sublist(2));
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static String _decodeUtf16WithBom(Uint8List bytes) {
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _decodeUtf16Le(bytes.sublist(2));
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _decodeUtf16Be(bytes.sublist(2));
    }
    return _decodeUtf16Le(bytes);
  }

  static String _decodeUtf16Le(Uint8List bytes) {
    final codeUnits = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final cu = bytes[i] | (bytes[i + 1] << 8);
      if (cu != 0) codeUnits.add(cu);
    }
    return String.fromCharCodes(codeUnits);
  }

  static String _decodeUtf16Be(Uint8List bytes) {
    final codeUnits = <int>[];
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final cu = (bytes[i] << 8) | bytes[i + 1];
      if (cu != 0) codeUnits.add(cu);
    }
    return String.fromCharCodes(codeUnits);
  }
}

final lyricsServiceProvider = Provider<LyricsService>((ref) => LyricsService());

final songLyricsProvider = FutureProvider.autoDispose
    .family<SongLyrics?, SongModel>((ref, song) async {
      final service = ref.watch(lyricsServiceProvider);
      return service.loadLyricsForSong(song);
    });
