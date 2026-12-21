import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:spotyfa/core/platform/platform_capabilities.dart';
import 'package:spotyfa/core/utils/default_artwork_service.dart';

enum ArtworkQuality { thumbnail, highRes }

/// Diagnostic helper for artwork cache tracing
void _logArtwork(String message) {
  debugPrint('ARTWORK_DEBUG: $message');
}

/// Quality-aware, dual-tier offline artwork cache with deterministic 5-preset
/// built-in fallback covers.
///
/// Separates compact list thumbnails (`thumb_<id>`, 180px) from full-resolution
/// covers (`high_<id>`, up to 1024px) across memory LRU maps and persistent
/// disk files, prioritizes genuine embedded/MediaStore art whenever present,
/// and deterministically serves one of SpotyFa's 5 bundled artwork assets when
/// embedded artwork is absent.
class ArtworkCache {
  static final OnAudioQuery _audioQuery = OnAudioQuery();

  static final LinkedHashMap<String, Uint8List> _thumbMemory = LinkedHashMap();
  static final LinkedHashMap<String, Uint8List> _highResMemory =
      LinkedHashMap();
  static final Set<String> _knownMissing = <String>{};
  static final Map<String, Future<Uint8List?>> _inFlight = {};

  static const int _maxThumbMemoryEntries = 140;
  static const int _maxHighResMemoryEntries = 20;
  static const int _maxDiskThumbFiles = 320;
  static const int _maxDiskHighResFiles = 80;

  static Directory? _cacheDir;
  static bool _diskUnavailable = false;
  static bool _isPruning = false;

  static String _cacheKey(int songId, ArtworkQuality quality) {
    final prefix = quality == ArtworkQuality.highRes ? 'high' : 'thumb';
    return '${prefix}_$songId';
  }

  static Future<Directory?> _getDiskCacheDir() async {
    if (_diskUnavailable) return null;
    if (_cacheDir != null) return _cacheDir;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory(p.join(docs.path, 'artwork_cache'));
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      _cacheDir = dir;
      return dir;
    } on MissingPluginException {
      _diskUnavailable = true;
      return null;
    } catch (_) {
      return null;
    }
  }

  static Uint8List? getCachedMemory(int songId, ArtworkQuality quality) {
    final key = _cacheKey(songId, quality);
    final map = quality == ArtworkQuality.highRes
        ? _highResMemory
        : _thumbMemory;
    final hit = map.remove(key);
    if (hit != null) {
      map[key] = hit;
    }
    return hit;
  }

  static void _putMemory(int songId, ArtworkQuality quality, Uint8List bytes) {
    final key = _cacheKey(songId, quality);
    final map = quality == ArtworkQuality.highRes
        ? _highResMemory
        : _thumbMemory;
    final maxEntries = quality == ArtworkQuality.highRes
        ? _maxHighResMemoryEntries
        : _maxThumbMemoryEntries;

    map.remove(key);
    map[key] = bytes;
    while (map.length > maxEntries) {
      map.remove(map.keys.first);
    }
  }

  /// Clears cached "missing" probes (for example when a track's tags or URI update)
  /// so newly embedded artwork takes precedence immediately.
  static void invalidateMissing(int songId) {
    _knownMissing.remove(_cacheKey(songId, ArtworkQuality.thumbnail));
    _knownMissing.remove(_cacheKey(songId, ArtworkQuality.highRes));
  }

  /// Removes all memory and disk artwork cached for a deleted song.
  static Future<void> removeSongArtwork(int songId) async {
    for (final quality in ArtworkQuality.values) {
      final key = _cacheKey(songId, quality);
      if (quality == ArtworkQuality.highRes) {
        _highResMemory.remove(key);
      } else {
        _thumbMemory.remove(key);
      }
      _knownMissing.remove(key);
      _inFlight.remove(key);
    }
    try {
      final dir = await _getDiskCacheDir();
      if (dir == null) return;
      for (final quality in ArtworkQuality.values) {
        final key = _cacheKey(songId, quality);
        final file = File(p.join(dir.path, '$key.jpg'));
        if (await file.exists()) {
          await file.delete();
        }
      }
    } catch (_) {}
  }

  /// Retrieves cached or freshly decoded embedded/MediaStore artwork bytes at [quality].
  /// Returns `null` when only fallback artwork is available.
  static Future<Uint8List?> getArtworkBytes(
    int songId, {
    String? uri,
    ArtworkQuality quality = ArtworkQuality.thumbnail,
  }) {
    final key = _cacheKey(songId, quality);

    final memHit = getCachedMemory(songId, quality);
    if (memHit != null) {
      return Future.value(memHit);
    }
    if (_knownMissing.contains(key)) {
      return Future.value(null);
    }

    final existingFuture = _inFlight[key];
    if (existingFuture != null) {
      return existingFuture;
    }

    final future = _loadArtworkInternal(
      songId: songId,
      uri: uri,
      quality: quality,
      key: key,
    );
    _inFlight[key] = future;
    future.whenComplete(() => _inFlight.remove(key));
    return future;
  }

  /// Resolves artwork with explicit distinction between real embedded/MediaStore
  /// artwork and built-in deterministic fallback covers.
  static Future<ResolvedArtwork> resolveArtwork(
    int songId, {
    String? uri,
    String? title,
    String? artist,
    ArtworkQuality quality = ArtworkQuality.thumbnail,
    bool loadFallbackBytes = false,
  }) async {
    final embedded = await getArtworkBytes(songId, uri: uri, quality: quality);
    if (embedded != null && embedded.isNotEmpty) {
      return ResolvedArtwork.embedded;
    }

    final index = DefaultArtworkService.selectIndex(
      songId: songId,
      uri: uri,
      title: title,
      artist: artist,
    );

    if (loadFallbackBytes) {
      await DefaultArtworkService.loadFallbackBytes(index);
    }

    return ResolvedArtwork.fallback;
  }

  static Future<Uint8List?> _loadArtworkInternal({
    required int songId,
    required String? uri,
    required ArtworkQuality quality,
    required String key,
  }) async {
    // 1. Check persistent offline disk cache for this exact quality tier
    final cacheDir = await _getDiskCacheDir();
    if (cacheDir != null) {
      final diskFile = File(p.join(cacheDir.path, '$key.jpg'));
      if (diskFile.existsSync()) {
        try {
          final bytes = await diskFile.readAsBytes();
          if (bytes.isNotEmpty) {
            _putMemory(songId, quality, bytes);
            return bytes;
          }
        } catch (_) {}
      }
    }

    // 2. Fetch fresh bytes from MediaStore or embedded ID3 metadata
    Uint8List? fetched;
    if (songId > 0 && !isWindowsDesktop) {
      fetched = await _fetchMediaStoreArtwork(songId, quality);
    }
    if ((fetched == null || fetched.isEmpty) && uri != null && uri.isNotEmpty) {
      fetched = await _extractId3EmbeddedPicture(uri);
    }

    if (fetched == null || fetched.isEmpty) {
      _knownMissing.add(key);
      return null;
    }

    _putMemory(songId, quality, fetched);

    // 3. Persist offline cleanly under quality-specific key
    if (cacheDir != null) {
      try {
        final diskFile = File(p.join(cacheDir.path, '$key.jpg'));
        await diskFile.writeAsBytes(fetched, flush: true);
        unawaited(_pruneDiskCache(cacheDir, quality));
      } catch (_) {}
    }

    return fetched;
  }

  static Future<Uint8List?> _fetchMediaStoreArtwork(
    int songId,
    ArtworkQuality quality,
  ) async {
    if (isWindowsDesktop) return null;
    try {
      final targetSize = quality == ArtworkQuality.highRes ? 1024 : 180;
      final targetQuality = quality == ArtworkQuality.highRes ? 100 : 85;
      final primary = await _audioQuery.queryArtwork(
        songId,
        ArtworkType.AUDIO,
        format: ArtworkFormat.JPEG,
        size: targetSize,
        quality: targetQuality,
      );
      if (primary != null && primary.isNotEmpty) {
        return primary;
      }

      // Some Android providers reject size 1024; retry 600px before giving up
      if (quality == ArtworkQuality.highRes) {
        final fallback = await _audioQuery.queryArtwork(
          songId,
          ArtworkType.AUDIO,
          format: ArtworkFormat.JPEG,
          size: 600,
          quality: 95,
        );
        if (fallback != null && fallback.isNotEmpty) {
          return fallback;
        }
      }
      return null;
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Extracts embedded ID3v2 APIC cover artwork from local MP3 files cleanly
  /// without requiring external native metadata plugins.
  static Future<Uint8List?> _extractId3EmbeddedPicture(String rawUri) async {
    try {
      final parsed = Uri.tryParse(rawUri);
      final File file;
      if (parsed != null && parsed.scheme == 'file') {
        file = File.fromUri(parsed);
      } else if (parsed == null || parsed.scheme.isEmpty) {
        file = File(rawUri);
      } else {
        return null;
      }
      if (!file.existsSync()) return null;

      final raf = await file.open(mode: FileMode.read);
      try {
        final header = await raf.read(10);
        if (header.length < 10 ||
            header[0] != 0x49 || // 'I'
            header[1] != 0x44 || // 'D'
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

        // Cap tag scan to 4 MB to guarantee bounded memory use
        if (tagSize <= 0 || tagSize > 4 * 1024 * 1024) return null;
        final tagBytes = await raf.read(tagSize);
        if (tagBytes.length < 10) return null;

        var offset = 0;
        // Skip optional ID3v2 extended header if flag bit 6 (0x40) is set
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

          int frameSize;
          if (majorVersion == 4) {
            frameSize =
                ((tagBytes[offset + 4] & 0x7f) << 21) |
                ((tagBytes[offset + 5] & 0x7f) << 14) |
                ((tagBytes[offset + 6] & 0x7f) << 7) |
                (tagBytes[offset + 7] & 0x7f);
          } else {
            frameSize =
                (tagBytes[offset + 4] << 24) |
                (tagBytes[offset + 5] << 16) |
                (tagBytes[offset + 6] << 8) |
                tagBytes[offset + 7];
          }

          offset += 10;
          if (frameSize <= 0 || offset + frameSize > tagBytes.length) break;

          if (frameId == 'APIC') {
            return _parseApicPayload(
              tagBytes.sublist(offset, offset + frameSize),
            );
          }
          offset += frameSize;
        }
        return null;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return null;
    }
  }

  static Uint8List? _parseApicPayload(Uint8List payload) {
    if (payload.length < 8) return null;
    final encoding = payload[0];
    var i = 1;
    while (i < payload.length && payload[i] != 0) {
      i++;
    }
    i++;
    if (i >= payload.length) return null;

    i++; // Skip picture type byte
    if (i >= payload.length) return null;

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
    final imageBytes = payload.sublist(i);
    if (imageBytes.length < 16) return null;
    return Uint8List.fromList(imageBytes);
  }

  static Future<void> _pruneDiskCache(
    Directory dir,
    ArtworkQuality quality,
  ) async {
    if (_isPruning) return;
    _isPruning = true;
    try {
      final prefix = quality == ArtworkQuality.highRes ? 'high_' : 'thumb_';
      final maxFiles = quality == ArtworkQuality.highRes
          ? _maxDiskHighResFiles
          : _maxDiskThumbFiles;
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => p.basename(f.path).startsWith(prefix))
          .toList();
      if (files.length <= maxFiles) return;
      files.sort(
        (a, b) => a.statSync().modified.compareTo(b.statSync().modified),
      );
      final deleteCount = files.length - (maxFiles * 0.8).round();
      for (var i = 0; i < deleteCount && i < files.length; i++) {
        try {
          files[i].deleteSync();
        } catch (_) {}
      }
    } catch (_) {
    } finally {
      _isPruning = false;
    }
  }

  /// Returns a file:// URI for Android notification / lock-screen MediaItem artwork.
  /// audio_service converts file:// artUri values into its `artCacheFile` extra,
  /// and its Android AudioService decodes the app-private file directly into the
  /// MediaSession bitmap. This avoids FileProvider content:// resolution issues
  /// (the cache lives under getApplicationDocumentsDirectory(), which is not
  /// covered by the manifest's `<files-path>` declaration).
  /// Always falls back to the deterministic built-in cover asset file if
  /// embedded or MediaStore art is unavailable.
  static Future<Uri?> getArtworkFileUri(
    int songId, {
    String? uri,
    String? title,
    String? artist,
    ArtworkQuality quality = ArtworkQuality.highRes,
  }) async {
    _logArtwork('[getArtworkFileUri] START songId=$songId quality=$quality uri=$uri');
    final dir = await _getDiskCacheDir();
    if (dir == null) {
      _logArtwork('[getArtworkFileUri] dir=null songId=$songId');
      return null;
    }

    final bytes = await getArtworkBytes(songId, uri: uri, quality: quality);
    _logArtwork('[getArtworkFileUri] getArtworkBytes songId=$songId bytes=${bytes?.length ?? "null"}');
    if (bytes != null && bytes.isNotEmpty) {
      final file = File(p.join(dir.path, '${_cacheKey(songId, quality)}.jpg'));
      if (!file.existsSync()) {
        await file.writeAsBytes(bytes, flush: true);
        _logArtwork('[getArtworkFileUri] wrote file songId=$songId path=${file.path} size=${file.lengthSync()}');
      } else {
        _logArtwork('[getArtworkFileUri] file exists songId=$songId size=${file.lengthSync()}');
      }
      // Use a file:// URI so audio_service forwards the absolute file path to
      // its Android AudioService, which decodes it directly from app-private
      // storage into the MediaSession artwork bitmap.
      final fileUri = Uri.file(file.path);
      _logArtwork('[getArtworkFileUri] returning fileUri=$fileUri');
      return fileUri;
    }

    _logArtwork('[getArtworkFileUri] no embedded art, trying fallback songId=$songId');
    // For fallback artwork, also use file:// (fallback files are in same cache dir)
    final fallbackUri = await DefaultArtworkService.getFallbackFileUri(
      songId: songId,
      cacheDir: dir,
      uri: uri,
      title: title,
      artist: artist,
    );
    _logArtwork('[getArtworkFileUri] fallbackUri=$fallbackUri');
    if (fallbackUri != null &&
        (fallbackUri.scheme == 'file' || fallbackUri.scheme == 'content')) {
      _logArtwork('[getArtworkFileUri] returning fallbackUri=$fallbackUri');
      return fallbackUri;
    }
    _logArtwork('[getArtworkFileUri] returning null');
    return fallbackUri;
  }

  static Widget buildArtwork(
    int songId, {
    String? uri,
    String? title,
    String? artist,
    double size = 48,
    double borderRadius = 8,
    ArtworkQuality quality = ArtworkQuality.thumbnail,
  }) {
    return _CachedArtworkImage(
      key: ValueKey('art_${quality.name}_$songId'),
      songId: songId,
      uri: uri,
      title: title,
      artist: artist,
      size: size,
      borderRadius: borderRadius,
      quality: quality,
    );
  }
}

class _CachedArtworkImage extends StatefulWidget {
  final int songId;
  final String? uri;
  final String? title;
  final String? artist;
  final double size;
  final double borderRadius;
  final ArtworkQuality quality;

  const _CachedArtworkImage({
    super.key,
    required this.songId,
    required this.uri,
    required this.title,
    required this.artist,
    required this.size,
    required this.borderRadius,
    required this.quality,
  });

  @override
  State<_CachedArtworkImage> createState() => _CachedArtworkImageState();
}

class _CachedArtworkImageState extends State<_CachedArtworkImage> {
  Uint8List? _bytes;
  int _loadGeneration = 0;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadAsync();
  }

  @override
  void didUpdateWidget(covariant _CachedArtworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.songId != widget.songId ||
        oldWidget.uri != widget.uri ||
        oldWidget.quality != widget.quality) {
      _isLoading = true;
      _loadAsync();
    }
  }

  Future<void> _loadAsync() async {
    // Immediately clear loading state so build shows placeholder on next frame
    if (mounted) {
      setState(() => _isLoading = false);
    }

    // Now do the actual async work after this frame
    await _loadArtworkInternalAsync();
  }

  Future<void> _loadArtworkInternalAsync() async {
    final generation = ++_loadGeneration;

    // Check memory cache first (synchronous, safe)
    final immediate = ArtworkCache.getCachedMemory(
      widget.songId,
      widget.quality,
    );
    if (immediate != null) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _bytes = immediate;
          _isLoading = false;
        });
      }
      return;
    }

    if (mounted && _bytes != null && _isLoading) {
      // Reset so we can set new value
      setState(() => _bytes = null);
    }

    // Async: Fetch from disk or MediaStore - this won't block the UI
    final fetched = await ArtworkCache.getArtworkBytes(
      widget.songId,
      uri: widget.uri,
      quality: widget.quality,
    );
    if (mounted && generation == _loadGeneration && fetched != null) {
      setState(() {
        _bytes = fetched;
        _isLoading = false;
      });
    } else if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Always show a placeholder immediately; artwork loads asynchronously
    final decodeWidth = widget.quality == ArtworkQuality.highRes ? 1024 : 180;
    final fallbackAssetPath = DefaultArtworkService.assetPathForTrack(
      songId: widget.songId,
      uri: widget.uri,
      title: widget.title,
      artist: widget.artist,
    );

    final fallbackWidget = ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: Image.asset(
        fallbackAssetPath,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        cacheWidth: decodeWidth,
        gaplessPlayback: true,
        filterQuality: widget.quality == ArtworkQuality.highRes
            ? FilterQuality.high
            : FilterQuality.medium,
      ),
    );

    // If still loading, show fallback immediately; artwork will replace it when ready
    if (_isLoading) {
      return fallbackWidget;
    }

    final bytes = _bytes;
    if (bytes == null || bytes.isEmpty) {
      // No artwork available yet; show fallback
      return fallbackWidget;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: Image.memory(
        bytes,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        cacheWidth: decodeWidth,
        gaplessPlayback: true,
        filterQuality: widget.quality == ArtworkQuality.highRes
            ? FilterQuality.high
            : FilterQuality.medium,
        errorBuilder: (_, __, ___) => fallbackWidget,
      ),
    );
  }
}

class ResolvedArtwork {
  ResolvedArtwork._();

  /// Artwork was found as embedded/MediaStore metadata
  static ResolvedArtwork embedded = ResolvedArtwork._();

  /// Only built-in fallback artwork is available
  static ResolvedArtwork fallback = ResolvedArtwork._();

  /// Indicates embedded art was found
  bool get isEmbedded => true;

  /// Indicates only fallback art is available
  bool get isFallback => false;
}