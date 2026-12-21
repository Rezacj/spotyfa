import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:spotyfa/core/platform/platform_capabilities.dart';
import 'package:spotyfa/data/models/song_model.dart';

class WindowsMediaMetadata {
  final String? title;
  final String? artist;
  final String? album;
  final int durationMs;

  const WindowsMediaMetadata({
    this.title,
    this.artist,
    this.album,
    this.durationMs = 0,
  });
}

class WindowsScanProgress {
  final int processedFiles;
  final int songsFound;
  final String currentFile;

  const WindowsScanProgress({
    required this.processedFiles,
    required this.songsFound,
    required this.currentFile,
  });
}

class WindowsLibraryScanResult {
  final List<SongModel> songs;
  final bool isComplete;
  final int failedEntries;

  const WindowsLibraryScanResult({
    required this.songs,
    required this.isComplete,
    this.failedEntries = 0,
  });
}

class WindowsLibraryScanner {
  const WindowsLibraryScanner._();

  static Future<WindowsLibraryScanResult> scanFolder(
    String folderPath, {
    required bool isEn,
    void Function(WindowsScanProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final root = Directory(folderPath);
    if (!root.existsSync()) {
      return const WindowsLibraryScanResult(
        songs: [],
        isComplete: false,
      );
    }

    final songs = <SongModel>[];
    final usedIds = <int>{};
    var processed = 0;
    var isComplete = true;
    var failedEntries = 0;

    final stream = root
        .list(recursive: true, followLinks: false)
        .handleError((Object _) {
          // An inaccessible subfolder or directory enumeration failure means
          // the scan is partial and must not trigger stale-record deletion.
          isComplete = false;
          failedEntries++;
        });

    await for (final entity in stream) {
      if (isCancelled != null && isCancelled()) {
        isComplete = false;
        break;
      }
      if (entity is! File) continue;
      processed++;
      final path = p.normalize(entity.path);
      final extension = p.extension(path).replaceFirst('.', '').toLowerCase();
      if (!windowsSupportedAudioExtensions.contains(extension)) {
        if (processed % 25 == 0) {
          onProgress?.call(
            WindowsScanProgress(
              processedFiles: processed,
              songsFound: songs.length,
              currentFile: path,
            ),
          );
        }
        continue;
      }

      FileStat stat;
      try {
        stat = entity.statSync();
      } catch (_) {
        isComplete = false;
        failedEntries++;
        continue;
      }
      if (stat.size <= 0) continue;

      WindowsMediaMetadata metadata;
      try {
        metadata = await WindowsMediaMetadataReader.read(entity);
      } catch (_) {
        // The file exists and is readable enough to enumerate, but metadata
        // extraction failed. Keep it in the library with filename fallback
        // instead of dropping it and risking deletion during stale cleanup.
        metadata = const WindowsMediaMetadata();
      }

      try {
        final uri = Uri.file(path).toString();
        final displayName = p.basename(path);
        final parsedName = _parseFileName(
          p.basenameWithoutExtension(path),
          isEn: isEn,
        );
        var audioId = _stableAudioId(path);
        while (usedIds.contains(audioId)) {
          audioId = audioId == -1 ? -2 : audioId - 1;
        }
        usedIds.add(audioId);

        final cleanTitle = _nonEmpty(metadata.title) ?? parsedName.$2;
        final cleanArtist = _nonEmpty(metadata.artist) ?? parsedName.$1;
        final cleanAlbum =
            _nonEmpty(metadata.album) ?? (isEn ? 'Local Music' : 'موسیقی محلی');

        songs.add(
          SongModel.create(
            audioId: audioId,
            title: cleanTitle,
            artist: cleanArtist,
            album: cleanAlbum,
            uri: uri,
            duration: metadata.durationMs > 0 ? metadata.durationMs : 0,
            size: stat.size,
            displayName: displayName,
          ),
        );
      } catch (_) {
        isComplete = false;
        failedEntries++;
      }

      if (processed % 5 == 0 || songs.length % 5 == 0) {
        onProgress?.call(
          WindowsScanProgress(
            processedFiles: processed,
            songsFound: songs.length,
            currentFile: path,
          ),
        );
      }
    }
    onProgress?.call(
      WindowsScanProgress(
        processedFiles: processed,
        songsFound: songs.length,
        currentFile: folderPath,
      ),
    );
    return WindowsLibraryScanResult(
      songs: songs,
      isComplete: isComplete,
      failedEntries: failedEntries,
    );
  }

  /// Returns the same stable negative audio id used by the folder scanner.
  static int stableAudioIdForPath(String path) =>
      _stableAudioId(p.normalize(path));

  /// Parses a filename using the same artist/title rules as the folder scanner.
  static (String, String) parseFileName(
    String rawBaseName, {
    required bool isEn,
  }) => _parseFileName(rawBaseName, isEn: isEn);

  static String? _nonEmpty(String? value) {
    if (value == null) return null;
    final trimmed = value.replaceAll('\u0000', '').trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static (String, String) _parseFileName(
    String rawBaseName, {
    required bool isEn,
  }) {
    final cleaned = rawBaseName.replaceAll('_', ' ').trim();
    if (cleaned.contains(' - ')) {
      final parts = cleaned.split(' - ');
      if (parts.length >= 2) {
        final artist = parts.first.trim();
        final title = parts.sublist(1).join(' - ').trim();
        if (artist.isNotEmpty && title.isNotEmpty) return (artist, title);
      }
    }
    return (
      isEn ? 'Unknown Artist' : 'هنرمند ناشناس',
      cleaned.isNotEmpty
          ? cleaned
          : (isEn ? 'Untitled Track' : 'آهنگ بدون نام'),
    );
  }

  static int _stableAudioId(String normalizedPath) {
    final seed = normalizedPath.toLowerCase();
    var hash = 0x811c9dc5;
    for (final unit in seed.codeUnits) {
      hash ^= unit & 0xff;
      hash = (hash * 0x01000193) & 0x7fffffff;
      hash ^= (unit >> 8) & 0xff;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return -((hash & 0x7fffffff) + 1000);
  }
}

class WindowsMediaMetadataReader {
  const WindowsMediaMetadataReader._();

  static Future<WindowsMediaMetadata> read(File file) async {
    final extension = p.extension(file.path).toLowerCase();
    if (extension == '.wav') {
      return _readWav(file);
    }
    if (extension == '.mp3') {
      return _readMp3(file);
    }
    return const WindowsMediaMetadata();
  }

  static Future<WindowsMediaMetadata> _readMp3(File file) async {
    String? title;
    String? artist;
    String? album;
    int? taggedDurationMs;
    int audioStart = 0;

    try {
      final raf = await file.open(mode: FileMode.read);
      try {
        final header = await raf.read(10);
        if (header.length >= 10 &&
            header[0] == 0x49 &&
            header[1] == 0x44 &&
            header[2] == 0x33) {
          final majorVersion = header[3];
          final flags = header[5];
          final tagSize =
              ((header[6] & 0x7f) << 21) |
              ((header[7] & 0x7f) << 14) |
              ((header[8] & 0x7f) << 7) |
              (header[9] & 0x7f);
          audioStart = 10 + tagSize + ((flags & 0x10) != 0 ? 10 : 0);
          if (tagSize > 0 && tagSize <= 4 * 1024 * 1024) {
            final tagBytes = await raf.read(tagSize);
            if (majorVersion >= 3 && majorVersion <= 4) {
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
                offset += majorVersion == 4 ? extSize : extSize + 4;
              }
              while (offset + 10 <= tagBytes.length) {
                final id = String.fromCharCodes(
                  tagBytes.sublist(offset, offset + 4),
                );
                if (id == '\u0000\u0000\u0000\u0000') break;
                final frameSize = majorVersion == 4
                    ? (((tagBytes[offset + 4] & 0x7f) << 21) |
                          ((tagBytes[offset + 5] & 0x7f) << 14) |
                          ((tagBytes[offset + 6] & 0x7f) << 7) |
                          (tagBytes[offset + 7] & 0x7f))
                    : ((tagBytes[offset + 4] << 24) |
                          (tagBytes[offset + 5] << 16) |
                          (tagBytes[offset + 6] << 8) |
                          tagBytes[offset + 7]);
                offset += 10;
                if (frameSize <= 0 || offset + frameSize > tagBytes.length) {
                  break;
                }
                final frame = tagBytes.sublist(offset, offset + frameSize);
                offset += frameSize;
                if (id == 'TIT2' ||
                    id == 'TPE1' ||
                    id == 'TALB' ||
                    id == 'TLEN') {
                  final text = _decodeId3Text(frame);
                  if (id == 'TIT2') title ??= _clean(text);
                  if (id == 'TPE1') artist ??= _clean(text);
                  if (id == 'TALB') album ??= _clean(text);
                  if (id == 'TLEN') {
                    final len = int.tryParse(text.replaceAll('\u0000', '').trim());
                    if (len != null && len > 0) taggedDurationMs = len;
                  }
                }
              }
            }
          }
        }
      } finally {
        await raf.close();
      }
    } catch (_) {}

    // ID3v1 fallback.
    try {
      if (title == null || artist == null || album == null) {
        final length = file.lengthSync();
        if (length > 128) {
          final raf = await file.open(mode: FileMode.read);
          try {
            await raf.setPosition(length - 128);
            final v1 = await raf.read(128);
            if (v1.length == 128 &&
                v1[0] == 0x54 &&
                v1[1] == 0x41 &&
                v1[2] == 0x47) {
              title ??= _clean(latin1.decode(v1.sublist(3, 33)));
              artist ??= _clean(latin1.decode(v1.sublist(33, 63)));
              album ??= _clean(latin1.decode(v1.sublist(63, 93)));
            }
          } finally {
            await raf.close();
          }
        }
      }
    } catch (_) {}

    var durationMs = taggedDurationMs ?? 0;
    if (durationMs <= 0) {
      durationMs = await _estimateMp3Duration(file, audioStart);
    }
    return WindowsMediaMetadata(
      title: title,
      artist: artist,
      album: album,
      durationMs: durationMs,
    );
  }

  static String? _clean(String? value) {
    if (value == null) return null;
    final trimmed = value.replaceAll('\u0000', '').trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String _decodeId3Text(Uint8List frame) {
    if (frame.isEmpty) return '';
    final encoding = frame[0];
    final data = frame.sublist(1);
    if (data.isEmpty) return '';
    try {
      if (encoding == 0) {
        final end = data.indexOf(0);
        return latin1.decode(end < 0 ? data : data.sublist(0, end));
      }
      if (encoding == 3) {
        final end = data.indexOf(0);
        return utf8.decode(
          end < 0 ? data : data.sublist(0, end),
          allowMalformed: true,
        );
      }
      // UTF-16 with BOM (1) or big endian (2).
      var littleEndian = encoding == 1;
      var start = 0;
      if (encoding == 1 && data.length >= 2) {
        if (data[0] == 0xFF && data[1] == 0xFE) {
          littleEndian = true;
          start = 2;
        } else if (data[0] == 0xFE && data[1] == 0xFF) {
          littleEndian = false;
          start = 2;
        }
      }
      final units = <int>[];
      for (var i = start; i + 1 < data.length; i += 2) {
        final unit = littleEndian
            ? data[i] | (data[i + 1] << 8)
            : (data[i] << 8) | data[i + 1];
        if (unit == 0) break;
        units.add(unit);
      }
      return String.fromCharCodes(units);
    } catch (_) {
      return '';
    }
  }

  static Future<int> _estimateMp3Duration(File file, int audioStart) async {
    try {
      final raf = await file.open(mode: FileMode.read);
      try {
        await raf.setPosition(audioStart);
        final bytes = await raf.read(64 * 1024);
        for (var i = 0; i + 4 <= bytes.length; i++) {
          if (bytes[i] == 0xFF && (bytes[i + 1] & 0xE0) == 0xE0) {
            final b1 = bytes[i + 1];
            final versionBits = (b1 >> 3) & 0x03;
            final layerBits = (b1 >> 1) & 0x03;
            if (versionBits == 1 || layerBits == 0) continue;
            final b2 = bytes[i + 2];
            final bitrateIndex = (b2 >> 4) & 0x0F;
            final sampleRateIndex = (b2 >> 2) & 0x03;
            if (bitrateIndex == 0 || bitrateIndex == 15) continue;
            if (sampleRateIndex == 3) continue;
            final isMpeg1 = versionBits == 3;
            final isLayer1 = layerBits == 3;
            final isLayer2 = layerBits == 2;
            const mpeg1Layer1 = [
              0,
              32,
              64,
              96,
              128,
              160,
              192,
              224,
              256,
              288,
              320,
              352,
              384,
              416,
              448,
            ];
            const mpeg1Layer2 = [
              0,
              32,
              48,
              56,
              64,
              80,
              96,
              112,
              128,
              160,
              192,
              224,
              256,
              320,
              384,
            ];
            const mpeg1Layer3 = [
              0,
              32,
              40,
              48,
              56,
              64,
              80,
              96,
              112,
              128,
              160,
              192,
              224,
              256,
              320,
            ];
            const mpeg2Layer1 = [
              0,
              32,
              48,
              56,
              64,
              80,
              96,
              112,
              128,
              144,
              160,
              176,
              192,
              224,
              256,
            ];
            const mpeg2Layer23 = [
              0,
              8,
              16,
              24,
              32,
              40,
              48,
              56,
              64,
              80,
              96,
              112,
              128,
              144,
              160,
            ];
            final int kbps;
            if (isMpeg1) {
              kbps = isLayer1
                  ? mpeg1Layer1[bitrateIndex]
                  : (isLayer2 ? mpeg1Layer2[bitrateIndex] : mpeg1Layer3[bitrateIndex]);
            } else {
              kbps = isLayer1
                  ? mpeg2Layer1[bitrateIndex]
                  : mpeg2Layer23[bitrateIndex];
            }
            if (kbps <= 0) continue;
            final fileLength = file.lengthSync();
            final audioBytes = (fileLength - (audioStart + i)).clamp(0, 1 << 40);
            return (audioBytes * 8 / (kbps * 1000) * 1000).round();
          }
        }
      } finally {
        await raf.close();
      }
    } catch (_) {}
    return 0;
  }

  static Future<WindowsMediaMetadata> _readWav(File file) async {
    String? title;
    String? artist;
    String? album;
    int durationMs = 0;
    try {
      final raf = await file.open(mode: FileMode.read);
      try {
        final header = await raf.read(12);
        if (header.length < 12 ||
            String.fromCharCodes(header.sublist(0, 4)) != 'RIFF' ||
            String.fromCharCodes(header.sublist(8, 12)) != 'WAVE') {
          return const WindowsMediaMetadata();
        }
        var byteRate = 0;
        final fileLength = file.lengthSync();
        while (await raf.position() + 8 <= fileLength) {
          final chunkHeader = await raf.read(8);
          if (chunkHeader.length < 8) break;
          final chunkId = String.fromCharCodes(chunkHeader.sublist(0, 4));
          final chunkSize = ByteData.sublistView(chunkHeader).getUint32(4, Endian.little);
          final chunkStart = await raf.position();
          if (chunkId == 'fmt ' && chunkSize >= 16) {
            final fmt = await raf.read(16);
            if (fmt.length >= 16) {
              byteRate = ByteData.sublistView(fmt).getUint32(8, Endian.little);
            }
          } else if (chunkId == 'data' && byteRate > 0) {
            durationMs = (chunkSize * 1000 / byteRate).round();
          } else if (chunkId == 'LIST' && chunkSize > 4 && chunkSize <= 1024 * 1024) {
            final list = await raf.read(chunkSize);
            if (list.length > 4 &&
                String.fromCharCodes(list.sublist(0, 4)) == 'INFO') {
              var offset = 4;
              while (offset + 8 <= list.length) {
                final id = String.fromCharCodes(list.sublist(offset, offset + 4));
                final size = ByteData.sublistView(list)
                    .getUint32(offset + 4, Endian.little);
                offset += 8;
                if (size <= 0 || offset + size > list.length) break;
                final value = _clean(
                  String.fromCharCodes(
                    list.sublist(offset, offset + size).where((b) => b != 0),
                  ),
                );
                if (id == 'INAM') title ??= value;
                if (id == 'IART') artist ??= value;
                if (id == 'IPRD') album ??= value;
                offset += size + (size.isOdd ? 1 : 0);
              }
            }
          }
          final next = chunkStart + chunkSize + (chunkSize.isOdd ? 1 : 0);
          if (next <= chunkStart || next > fileLength) break;
          await raf.setPosition(next);
        }
      } finally {
        await raf.close();
      }
    } catch (_) {}
    return WindowsMediaMetadata(
      title: title,
      artist: artist,
      album: album,
      durationMs: durationMs,
    );
  }
}
