import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Indicates whether resolved artwork came from embedded/MediaStore metadata
/// or from SpotyFa's built-in deterministic fallback covers.
enum ArtworkSource { embedded, fallback }

/// Result of resolving artwork for a track.
class ResolvedArtwork {
  final Uint8List? bytes;
  final String? fallbackAssetPath;
  final int? fallbackIndex;
  final ArtworkSource source;

  const ResolvedArtwork._({
    required this.source,
    this.bytes,
    this.fallbackAssetPath,
    this.fallbackIndex,
  });

  const ResolvedArtwork.embedded(Uint8List data)
    : this._(source: ArtworkSource.embedded, bytes: data);

  const ResolvedArtwork.fallback({
    required String assetPath,
    required int index,
    Uint8List? bytes,
  }) : this._(
         source: ArtworkSource.fallback,
         fallbackAssetPath: assetPath,
         fallbackIndex: index,
         bytes: bytes,
       );

  bool get isFallback => source == ArtworkSource.fallback;
  bool get isEmbedded => source == ArtworkSource.embedded;
}

/// Manages SpotyFa's five built-in offline default album covers.
///
/// Tracks without embedded or MediaStore artwork receive a stable,
/// deterministic preset cover derived via FNV-1a hashing so the same track
/// consistently renders the exact same cover across app restarts, list items,
/// MiniPlayer, NowPlaying, Story creator, and lock-screen notifications.
class DefaultArtworkService {
  static const int coverCount = 5;

  static const List<String> assetPaths = [
    'assets/covers/cover_1.png',
    'assets/covers/cover_2.png',
    'assets/covers/cover_3.png',
    'assets/covers/cover_4.png',
    'assets/covers/cover_5.png',
  ];

  static final Map<int, Uint8List> _memoryAssets = {};

  /// Computes a deterministic cover index in `0..4` from stable track metadata.
  static int selectIndex({
    required int songId,
    String? uri,
    String? title,
    String? artist,
  }) {
    final normalizedUri = (uri ?? '').trim();
    final seedInput = normalizedUri.isNotEmpty
        ? '$songId|$normalizedUri'
        : '$songId|${(title ?? '').trim()}|${(artist ?? '').trim()}';

    // Cross-run & cross-platform deterministic FNV-1a 32-bit hash.
    var hash = 0x811c9dc5;
    final bytes = utf8.encode(seedInput);
    for (final byte in bytes) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash % coverCount;
  }

  static String assetPathForIndex(int index) {
    final safeIndex = ((index % coverCount) + coverCount) % coverCount;
    return assetPaths[safeIndex];
  }

  static String assetPathForTrack({
    required int songId,
    String? uri,
    String? title,
    String? artist,
  }) {
    final index = selectIndex(
      songId: songId,
      uri: uri,
      title: title,
      artist: artist,
    );
    return assetPathForIndex(index);
  }

  /// Loads raw PNG bytes of a built-in default cover from the bundled Flutter asset.
  static Future<Uint8List?> loadFallbackBytes(int index) async {
    final safeIndex = ((index % coverCount) + coverCount) % coverCount;
    final cached = _memoryAssets[safeIndex];
    if (cached != null) return cached;

    try {
      final data = await rootBundle.load(assetPaths[safeIndex]);
      final bytes = data.buffer.asUint8List();
      if (bytes.isNotEmpty) {
        _memoryAssets[safeIndex] = bytes;
        return bytes;
      }
    } catch (_) {}
    return null;
  }

  /// Materializes the built-in PNG cover into [cacheDir] for Android notification
  /// & MediaSession `artUri` display when embedded cover art is missing.
  static Future<Uri?> getFallbackFileUri({
    required int songId,
    required Directory cacheDir,
    String? uri,
    String? title,
    String? artist,
  }) async {
    final index = selectIndex(
      songId: songId,
      uri: uri,
      title: title,
      artist: artist,
    );
    final outFile = File(
      p.join(cacheDir.path, 'default_cover_${index + 1}.png'),
    );
    if (outFile.existsSync() && outFile.lengthSync() > 0) {
      return Uri.file(outFile.path);
    }

    final bytes = await loadFallbackBytes(index);
    if (bytes == null || bytes.isEmpty) return null;
    try {
      await outFile.writeAsBytes(bytes, flush: true);
      return Uri.file(outFile.path);
    } catch (_) {
      return null;
    }
  }
}
