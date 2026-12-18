import 'dart:io';
import 'package:path_provider/path_provider.dart';

import '../../data/models/album_model.dart';
import '../../data/models/song_model.dart';

/// Gets the app's cache directory path for artwork caching.
/// This is a sync version that uses the app's internal cache directory.
/// On Android: /data/user/0/com.spotyfa.music/cache
/// On iOS: application's temporary directory
String _getTempDirPathSync() {
  // On Android, the app's cache directory is at a known path
  // We use the package name from the app (com.spotyfa.music)
  // This is the same directory that getTemporaryDirectory() returns on Android
  try {
    // First try the common Android cache paths
    const commonPaths = [
      '/data/user/0/com.spotyfa.music/cache',
      '/data/data/com.spotyfa.music/cache',
    ];
    
    for (final path in commonPaths) {
      final dir = Directory(path);
      if (dir.existsSync()) {
        return path;
      }
    }
    
    // If none exist, return the most common one (it will be created when needed)
    return '/data/user/0/com.spotyfa.music/cache';
  } catch (e) {
    // Fallback
    return '/data/user/0/com.spotyfa.music/cache';
  }
}

/// Resolves the actual file path for album artwork.
/// The artwork is cached in the temporary directory with the pattern:
/// `${tempDir}/artwork_${albumId}.jpg`
///
/// This should be used instead of directly accessing `song.albumArtPath`
/// which stores a virtual identifier like 'album_123', not a real file path.
Future<File?> resolveArtworkFile(SongModel song) async {
  // First check if the stored albumArtPath is an actual existing file
  if (song.albumArtPath != null && song.albumArtPath!.isNotEmpty) {
    final file = File(song.albumArtPath!);
    if (file.existsSync()) {
      return file;
    }
  }

  // Use mediaStoreAlbumId for artwork cache lookup, fall back to albumId
  final albumId = song.mediaStoreAlbumId ?? song.albumId;
  if (albumId == null) return null;

  // Check the standard cache location: ${tempDir}/artwork_${albumId}.jpg
  try {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/artwork_$albumId.jpg');
    if (file.existsSync()) {
      return file;
    }
  } catch (e) {
    // Ignore errors, return null
  }

  return null;
}

/// Synchronously checks if artwork file exists in the standard cache location.
/// Returns the file if it exists, null otherwise.
/// Use this for quick checks before falling back to async resolution.
File? resolveArtworkFileSync(SongModel song) {
  // First check if the stored albumArtPath is an actual existing file
  if (song.albumArtPath != null && song.albumArtPath!.isNotEmpty) {
    final file = File(song.albumArtPath!);
    if (file.existsSync()) {
      return file;
    }
  }

  // Use mediaStoreAlbumId for artwork cache lookup, fall back to albumId
  final albumId = song.mediaStoreAlbumId ?? song.albumId;
  if (albumId == null) return null;

  // Check the standard cache location: ${tempDir}/artwork_${albumId}.jpg
  // Same path used by ArtworkService._getCacheFile()
  try {
    final tempDirPath = _getTempDirPathSync();
    final file = File('$tempDirPath/artwork_$albumId.jpg');
    if (file.existsSync()) {
      return file;
    }
  } catch (e) {
    // Ignore errors, fall through to return null
  }

  return null;
}

/// Resolves the artwork URI for use with audio_service MediaItem.
/// Returns a file:// URI if artwork exists, null otherwise.
Future<Uri?> resolveArtworkUri(SongModel song) async {
  final file = await resolveArtworkFile(song);
  return file?.uri;
}

/// Resolves the actual file path for album artwork from AlbumModel.
/// The artwork is cached in the temporary directory with the pattern:
/// `${tempDir}/artwork_${albumId}.jpg`
///
/// The AlbumModel stores a virtual identifier in `artworkPath` like 'album_123'.
Future<File?> resolveAlbumArtworkFile(AlbumModel album) async {
  // First check if the stored artworkPath/coverPath is an actual existing file
  final virtualPath = album.artworkPath ?? album.coverPath;
  if (virtualPath != null && virtualPath.isNotEmpty) {
    final file = File(virtualPath);
    if (file.existsSync()) {
      return file;
    }

    // Extract albumId from the virtual path (format: 'album_123')
    int? albumId;
    if (virtualPath.startsWith('album_')) {
      albumId = int.tryParse(virtualPath.substring(6));
    } else {
      // Use the Isar ID as fallback (but this might not match MediaStore albumId)
      albumId = album.id;
    }

    if (albumId != null) {
      // Check the standard cache location: ${tempDir}/artwork_${albumId}.jpg
      try {
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/artwork_$albumId.jpg');
        if (file.existsSync()) {
          return file;
        }
      } catch (e) {
        // Ignore errors, return null
      }
    }
  } else {
    // No virtual path but we have an album ID - try with Isar ID
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/artwork_${album.id}.jpg');
      if (file.existsSync()) {
        return file;
      }
    } catch (e) {
      // Ignore errors, return null
    }
  }

  return null;
}

/// Synchronously checks if album artwork file exists in the standard cache location.
/// Returns the file if it exists, null otherwise.
/// Uses the same cache path as ArtworkService: ${tempDir}/artwork_${albumId}.jpg
File? resolveAlbumArtworkFileSync(AlbumModel album) {
  // First check if the stored artworkPath/coverPath is an actual existing file
  final virtualPath = album.artworkPath ?? album.coverPath;
  if (virtualPath != null && virtualPath.isNotEmpty) {
    final file = File(virtualPath);
    if (file.existsSync()) {
      return file;
    }

    // Extract albumId from the virtual path (format: 'album_123')
    int? albumId;
    if (virtualPath.startsWith('album_')) {
      albumId = int.tryParse(virtualPath.substring(6));
    } else {
      albumId = album.id;
    }

    if (albumId != null) {
      // Check the standard cache location: ${tempDir}/artwork_${albumId}.jpg
      // Same path used by ArtworkService._getCacheFile()
      try {
        final tempDirPath = _getTempDirPathSync();
        final file = File('$tempDirPath/artwork_$albumId.jpg');
        if (file.existsSync()) {
          return file;
        }
      } catch (e) {
        // Ignore errors, fall through
      }
    }
  } else {
    // No virtual path but we have an album ID - try with Isar ID
    try {
      final tempDirPath = _getTempDirPathSync();
      final file = File('$tempDirPath/artwork_${album.id}.jpg');
      if (file.existsSync()) {
        return file;
      }
    } catch (e) {
      // Ignore errors, fall through
    }
  }

  return null;
}