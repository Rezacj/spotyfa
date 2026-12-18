import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/datasources/local/audio_query_service.dart';
import '../../data/models/song_model.dart';

/// Central service for fetching and caching album artwork to disk.
/// This ensures artwork is available in all screens without re-fetching from MediaStore.
class ArtworkService {
  final AudioQueryService _audioQueryService;

  ArtworkService(this._audioQueryService);

  /// Gets the standard cache file path for an album ID
  static Future<File> _getCacheFile(int albumId) async {
    final dir = await getTemporaryDirectory();
    return File('${dir.path}/artwork_$albumId.jpg');
  }

  /// Checks if artwork is already cached on disk
  static Future<bool> isCached(int albumId) async {
    try {
      final file = await _getCacheFile(albumId);
      return file.existsSync();
    } catch (e) {
      return false;
    }
  }

  /// Fetches artwork from MediaStore and saves it to disk cache.
  /// Returns the cached file if successful, null otherwise.
  Future<File?> fetchAndCacheArtwork(int albumId) async {
    try {
      // First check if already cached
      if (await isCached(albumId)) {
        return await _getCacheFile(albumId);
      }

      // Fetch from MediaStore
      final bytes = await _audioQueryService.getAlbumArtwork(albumId);
      if (bytes == null) return null;

      // Save to disk cache
      final file = await _getCacheFile(albumId);
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } catch (e) {
      debugPrint('Error fetching and caching artwork for album $albumId: $e');
      return null;
    }
  }

  /// Fetches artwork for a song and saves it to disk cache.
  /// Returns the cached file if successful, null otherwise.
  Future<File?> fetchAndCacheArtworkForSong(SongModel song) async {
    // Use mediaStoreAlbumId for fetching from MediaStore, fall back to albumId
    final albumId = song.mediaStoreAlbumId ?? song.albumId;
    if (albumId == null) return null;
    return await fetchAndCacheArtwork(albumId);
  }

  /// Fetches artwork for an album and saves it to disk cache.
  /// Returns the cached file if successful, null otherwise.
  Future<File?> fetchAndCacheArtworkForAlbum(int albumId) async {
    return await fetchAndCacheArtwork(albumId);
  }

  /// Pre-caches artwork for multiple songs in background.
  /// Useful during app startup or after scanning.
  Future<void> preCacheArtworkForSongs(List<SongModel> songs) async {
    final uniqueAlbumIds = <int>{};
    for (final song in songs) {
      if (song.albumId != null) {
        uniqueAlbumIds.add(song.albumId!);
      }
    }

    // Process in batches to avoid overwhelming the system
    final albumIds = uniqueAlbumIds.toList();
    for (int i = 0; i < albumIds.length; i++) {
      await fetchAndCacheArtwork(albumIds[i]);
      
      // Small delay to avoid blocking UI
      if (i % 10 == 0) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  /// Pre-caches artwork for multiple albums in background.
  Future<void> preCacheArtworkForAlbums(List<int> albumIds) async {
    for (int i = 0; i < albumIds.length; i++) {
      await fetchAndCacheArtwork(albumIds[i]);
      
      // Small delay to avoid blocking UI
      if (i % 10 == 0) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  /// Gets the artwork file from disk cache (if exists).
  /// Does NOT fetch from MediaStore - only returns cached file.
  static Future<File?> getCachedArtworkFile(int albumId) async {
    try {
      final file = await _getCacheFile(albumId);
      if (file.existsSync()) {
        return file;
      }
    } catch (e) {
      debugPrint('Error getting cached artwork: $e');
    }
    return null;
  }

  /// Synchronously checks if artwork file exists in cache.
  static File? getCachedArtworkFileSync(int albumId) {
    try {
      // Use the same cache paths as the resolver
      const commonPaths = [
        '/data/user/0/com.spotyfa.music/cache',
        '/data/data/com.spotyfa.music/cache',
      ];

      for (final basePath in commonPaths) {
        final file = File('$basePath/artwork_$albumId.jpg');
        if (file.existsSync()) {
          return file;
        }
      }
    } catch (e) {
      debugPrint('Error getting cached artwork sync: $e');
    }
    return null;
  }
}

/// Provider for the ArtworkService
final artworkServiceProvider = Provider<ArtworkService>((ref) {
  final audioQueryService = ref.watch(audioQueryServiceProvider);
  return ArtworkService(audioQueryService);
});