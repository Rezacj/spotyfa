import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:spotyfa/core/constants/app_constants.dart';
import 'package:spotyfa/core/platform/platform_capabilities.dart';
import 'package:spotyfa/core/utils/artwork_cache.dart';
import 'package:spotyfa/data/datasources/local/audio_query_service.dart';
import 'package:spotyfa/data/datasources/local/isar_service.dart';
import 'package:spotyfa/data/datasources/local/shared_prefs_service.dart';
import 'package:spotyfa/data/datasources/local/windows_media_metadata.dart';
import 'package:spotyfa/data/models/album_model.dart';
import 'package:spotyfa/data/models/artist_model.dart';
import 'package:spotyfa/data/models/song_model.dart';

enum SongDeleteOutcome { deleted, cancelled, failed }

final musicRepositoryProvider = Provider<MusicRepositoryImpl>((ref) {
  final isar = ref.watch(isarServiceProvider);
  final audioQuery = ref.watch(audioQueryServiceProvider);
  final prefs = ref.watch(sharedPrefsServiceProvider);
  return MusicRepositoryImpl(isar, audioQuery, prefs);
});

class MusicRepositoryImpl {
  static const MethodChannel _mediaChannel = MethodChannel(
    'com.spotyfa.app/media_files',
  );

  final IsarService _isarService;
  final AudioQueryService _audioQueryService;
  final SharedPrefsService _prefs;
  final Future<Directory> Function()? _importedDirProvider;

  MusicRepositoryImpl(
    this._isarService,
    this._audioQueryService,
    this._prefs, {
    Future<Directory> Function()? importedDirProvider,
  }) : _importedDirProvider = importedDirProvider;

  bool _isRescanning = false;

  Future<Directory> getManagedImportDirectory() => _getManagedImportDir();

  /// Destination for incoming local-network transfers. Windows stores received
  /// music in the configured library folder; Android keeps its existing
  /// app-managed `imported_music` destination.
  Future<Directory> getTransferDestinationDirectory() async {
    if (!isWindowsDesktop) return _getManagedImportDir();

    final folderPath = _prefs.getSettings().musicFolderPath?.trim();
    if (folderPath == null || folderPath.isEmpty) {
      throw StateError('Music library folder is not configured.');
    }
    final directory = Directory(folderPath);
    if (!directory.existsSync()) {
      throw StateError('Music library folder is not available.');
    }
    return directory;
  }

  Future<Directory> _getManagedImportDir() async {
    if (_importedDirProvider != null) {
      final dir = await _importedDirProvider();
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      return dir;
    }
    final docsDir = await getApplicationDocumentsDirectory();
    final importDir = Directory(p.join(docsDir.path, 'imported_music'));
    if (!importDir.existsSync()) {
      importDir.createSync(recursive: true);
    }
    return importDir;
  }

  /// Synchronizes device MediaStore tracks with the local Isar cache.
  /// Preserves user favorites, play counts, timestamps, and valid app-managed
  /// imported tracks, while removing missing/deleted files and stale playlist IDs.
  Future<List<SongModel>> syncDeviceSongs({
    bool force = false,
    void Function(WindowsScanProgress progress)? onScanProgress,
  }) async {
    if (_isRescanning) {
      return await _isarService.getAllSongs();
    }
    _isRescanning = true;

    try {
      if (isWindowsDesktop) {
        return await _syncWindowsMusicFolder(
          force: force,
          onScanProgress: onScanProgress,
        );
      }

      final deviceSongs = await _audioQueryService.queryDeviceSongs();
      final localSongs = await _isarService.getAllSongs();

      final localByAudioId = <int, SongModel>{
        for (final s in localSongs) s.audioId: s,
      };
      final deviceAudioIds = <int>{for (final s in deviceSongs) s.audioId};

      final songsToUpsert = <SongModel>[];
      final validAudioIds = <int>{};

      for (final scanned in deviceSongs) {
        final existing = localByAudioId[scanned.audioId];
        if (existing != null) {
          // Preserve user-owned metadata
          scanned.id = existing.id;
          scanned.isFavorite = existing.isFavorite;
          scanned.playCount = existing.playCount;
          scanned.lastPlayed = existing.lastPlayed;
          scanned.addedAt = existing.addedAt;
        }
        validAudioIds.add(scanned.audioId);

        final needsUpdate =
            existing == null ||
            existing.title != scanned.title ||
            existing.artist != scanned.artist ||
            existing.album != scanned.album ||
            existing.uri != scanned.uri ||
            existing.duration != scanned.duration;
        if (needsUpdate || force) {
          songsToUpsert.add(scanned);
        }
      }

      // Preserve existing imported tracks stored offline and purge missing ones
      final staleIds = <int>[];
      for (final local in localSongs) {
        if (local.isImported) {
          final exists = _doesLocalAudioExist(local.uri);
          if (exists) {
            validAudioIds.add(local.audioId);
          } else {
            staleIds.add(local.id);
          }
        } else if (!deviceAudioIds.contains(local.audioId)) {
          staleIds.add(local.id);
        }
      }

      if (songsToUpsert.isNotEmpty || staleIds.isNotEmpty) {
        await _isarService.syncSongsAtomically(
          songsToUpsert: songsToUpsert,
          staleSongIds: staleIds,
          validAudioIds: validAudioIds,
        );
      }

      await _prefs.setLastScanTimestamp(DateTime.now().millisecondsSinceEpoch);

      return await _isarService.getAllSongs();
    } finally {
      _isRescanning = false;
    }
  }

  /// Windows desktop folder synchronization. Preserves favorites, play counts,
  /// timestamps, playlists/albums and app-managed imported files where possible,
  /// and matches renamed/moved files by identical size and duration so their
  /// user metadata survives path changes. If the configured folder is missing
  /// or inaccessible, existing records are kept intact instead of being wiped.
  Future<List<SongModel>> _syncWindowsMusicFolder({
    required bool force,
    void Function(WindowsScanProgress progress)? onScanProgress,
  }) async {
    final settings = _prefs.getSettings();
    final folderPath = settings.musicFolderPath?.trim();
    final localSongs = await _isarService.getAllSongs();
    if (folderPath == null || folderPath.isEmpty) return localSongs;

    final folder = Directory(folderPath);
    if (!folder.existsSync()) return localSongs;

    final isEn = settings.localeCode == 'en';
    final scanResult = await WindowsLibraryScanner.scanFolder(
      folderPath,
      isEn: isEn,
      onProgress: onScanProgress,
    );
    final scannedSongs = scanResult.songs;

    String normalizeUri(String raw) {
      try {
        final parsed = Uri.parse(raw);
        final path = parsed.scheme == 'file'
            ? File.fromUri(parsed).path
            : parsed.scheme.isEmpty
            ? raw
            : raw;
        return p.normalize(path).toLowerCase();
      } catch (_) {
        return raw.toLowerCase();
      }
    }

    final existingByUri = <String, SongModel>{
      for (final song in localSongs) normalizeUri(song.uri): song,
    };
    final matchedExistingIds = <int>{};
    final songsToUpsert = <SongModel>[];
    final validAudioIds = <int>{};

    for (final scanned in scannedSongs) {
      final normalizedUri = normalizeUri(scanned.uri);
      SongModel? existing = existingByUri[normalizedUri];
      if (existing == null) {
        final candidates = localSongs.where((candidate) {
          if (candidate.isImported) return false;
          if (matchedExistingIds.contains(candidate.audioId)) return false;
          if (candidate.size != scanned.size) return false;
          if (candidate.duration > 0 &&
              scanned.duration > 0 &&
              candidate.duration != scanned.duration) {
            return false;
          }
          return true;
        }).toList();
        if (candidates.length == 1) {
          existing = candidates.first;
        } else if (candidates.length > 1) {
          // Only match ambiguous size/duration candidates when the metadata
          // or filename also agrees; otherwise avoid stealing user metadata.
          for (final candidate in candidates) {
            if (candidate.title == scanned.title ||
                candidate.displayName == scanned.displayName) {
              existing = candidate;
              break;
            }
          }
        }
      }

      if (existing != null) {
        scanned.id = existing.id;
        scanned.audioId = existing.audioId;
        scanned.isFavorite = existing.isFavorite;
        scanned.playCount = existing.playCount;
        scanned.lastPlayed = existing.lastPlayed;
        scanned.addedAt = existing.addedAt;
        scanned.isImported = false;
        matchedExistingIds.add(existing.audioId);
      }
      validAudioIds.add(scanned.audioId);

      final needsUpdate =
          existing == null ||
          existing.title != scanned.title ||
          existing.artist != scanned.artist ||
          existing.album != scanned.album ||
          existing.uri != scanned.uri ||
          existing.duration != scanned.duration ||
          existing.displayName != scanned.displayName;
      if (needsUpdate || force) songsToUpsert.add(scanned);
    }

    // Stale-record cleanup is only safe after a confirmed complete scan.
    // Partial, cancelled, or inaccessible scans must never wipe the library.
    final staleIds = <int>[];
    if (scanResult.isComplete) {
      for (final local in localSongs) {
        if (local.isImported) {
          if (_doesLocalAudioExist(local.uri)) {
            validAudioIds.add(local.audioId);
          } else {
            staleIds.add(local.id);
          }
        } else if (!validAudioIds.contains(local.audioId)) {
          staleIds.add(local.id);
        }
      }
    } else {
      // Keep all existing valid records when the scan was partial.
      for (final local in localSongs) {
        validAudioIds.add(local.audioId);
      }
    }

    if (songsToUpsert.isNotEmpty || staleIds.isNotEmpty) {
      await _isarService.syncSongsAtomically(
        songsToUpsert: songsToUpsert,
        staleSongIds: staleIds,
        validAudioIds: validAudioIds,
      );
    }
    if (scanResult.isComplete) {
      await _prefs.setLastScanTimestamp(DateTime.now().millisecondsSinceEpoch);
    }
    return _isarService.getAllSongs();
  }

  /// Imports files or recursively expands dropped/opened desktop folders into
  /// the library using the existing imported_music pipeline.
  Future<int> importWindowsPaths(List<String> rawPaths) async {
    final files = <String>[];
    for (final raw in rawPaths) {
      final normalized = p.normalize(raw.trim());
      if (normalized.isEmpty) continue;
      final entityType = FileSystemEntity.typeSync(normalized);
      if (entityType == FileSystemEntityType.file) {
        files.add(normalized);
      } else if (entityType == FileSystemEntityType.directory) {
        try {
          await for (final entity in Directory(
            normalized,
          ).list(recursive: true, followLinks: false).handleError((_) {})) {
            if (entity is! File) continue;
            final ext = p
                .extension(entity.path)
                .replaceFirst('.', '')
                .toLowerCase();
            if (windowsSupportedAudioExtensions.contains(ext)) {
              files.add(entity.path);
            }
          }
        } catch (_) {}
      }
    }
    if (files.isEmpty) return 0;
    return importLocalAudioFiles(files);
  }

  /// Fast local library load from Isar; only scans device MediaStore when the
  /// local library has never been scanned.
  Future<List<SongModel>> getSongs() async {
    final songs = await _isarService.getAllSongs();
    if (songs.isEmpty && _prefs.getLastScanTimestamp() == null) {
      return await syncDeviceSongs();
    }
    return songs;
  }

  /// Imports user-selected audio files into persistent app-managed offline
  /// storage (`imported_music/`) so temporary file-picker cache cleanup or
  /// expiring external SAF permissions cannot break offline playback on restart.
  /// Deduplicates by original filename + byte size so re-imports never duplicate files.
  Future<int> importLocalAudioFiles(List<String> filePaths) async {
    final newSongs = <SongModel>[];
    final existingSongs = await _isarService.getAllSongs();
    final importDir = await _getManagedImportDir();
    final isEn = _prefs.getSettings().localeCode == 'en';

    for (final rawPath in filePaths) {
      if (rawPath.trim().isEmpty) continue;
      final normalizedSource = p.normalize(rawPath);
      final sourceFile = File(normalizedSource);
      if (!sourceFile.existsSync()) continue;

      final extWithDot = p.extension(normalizedSource).toLowerCase();
      final ext = extWithDot.replaceFirst('.', '');
      final allowedExtensions = isWindowsDesktop
          ? windowsSupportedAudioExtensions
          : AppConstants.supportedExtensions;
      if (ext.isNotEmpty && !allowedExtensions.contains(ext)) {
        continue;
      }

      final stat = sourceFile.statSync();
      if (stat.size <= 0) continue;

      final displayName = p.basename(normalizedSource);
      final baseName = p.basenameWithoutExtension(normalizedSource);
      final stableTag = '${displayName.toLowerCase()}_${stat.size}';
      final stableAudioId = -(stableTag.hashCode.abs() + 1);

      // Avoid duplicate import if track already exists in Isar by audioId or same size+name
      final duplicate = existingSongs.any(
        (s) =>
            s.audioId == stableAudioId ||
            (s.displayName.toLowerCase() == displayName.toLowerCase() &&
                s.size == stat.size),
      );
      if (duplicate) continue;

      final managedFileName = 'track_${stableAudioId.abs()}$extWithDot';
      final managedPath = p.normalize(p.join(importDir.path, managedFileName));
      final managedFile = File(managedPath);

      if (normalizedSource != managedPath) {
        if (!managedFile.existsSync() ||
            managedFile.statSync().size != stat.size) {
          await sourceFile.copy(managedPath);
        }
      }

      final managedUri = Uri.file(managedPath).toString();
      final existingByUri = await _isarService.getSongByUri(managedUri);
      if (existingByUri != null) continue;

      final parsed = _parseTrackName(baseName, isEn: isEn);
      var importedTitle = parsed.$2;
      var importedArtist = parsed.$1;
      var importedAlbum = isEn ? 'Imported Music' : 'فایل‌های افزوده‌شده';
      var importedDuration = 0;
      if (isWindowsDesktop) {
        try {
          final metadata = await WindowsMediaMetadataReader.read(
            File(managedPath),
          );
          if (metadata.title != null && metadata.title!.trim().isNotEmpty) {
            importedTitle = metadata.title!.trim();
          }
          if (metadata.artist != null && metadata.artist!.trim().isNotEmpty) {
            importedArtist = metadata.artist!.trim();
          }
          if (metadata.album != null && metadata.album!.trim().isNotEmpty) {
            importedAlbum = metadata.album!.trim();
          }
          importedDuration = metadata.durationMs;
        } catch (_) {}
      }
      final importedSong = SongModel.create(
        audioId: stableAudioId,
        title: importedTitle,
        artist: importedArtist,
        album: importedAlbum,
        uri: managedUri,
        duration: importedDuration,
        size: stat.size,
        displayName: displayName,
        isImported: true,
      );
      newSongs.add(importedSong);
      existingSongs.add(importedSong);
    }

    if (newSongs.isNotEmpty) {
      await _isarService.saveSongs(newSongs);
    }
    return newSongs.length;
  }

  /// Registers a verified audio file already committed atomically into the
  /// platform transfer destination into the local Isar database. Does not
  /// touch existing favorites or playlists.
  Future<SongModel> registerTransferredAudioFile({
    required File file,
    required String originalFileName,
    String? title,
    String? artist,
    String? album,
    int durationMs = 0,
  }) async {
    final destinationDir = await getTransferDestinationDirectory();
    final normalizedPath = p.normalize(file.path);
    final normalizedDestination = p.normalize(destinationDir.path);
    if (!p.isWithin(normalizedDestination, normalizedPath)) {
      throw ArgumentError(
        'Transferred file must reside inside the configured transfer destination.',
      );
    }

    final stat = await file.stat();
    if (stat.size <= 0) {
      throw StateError('Transferred file is empty.');
    }

    final isEn = _prefs.getSettings().localeCode == 'en';
    final managedUri = Uri.file(normalizedPath).toString();
    final existingByUri = await _isarService.getSongByUri(managedUri);
    if (existingByUri != null) {
      return existingByUri;
    }

    if (isWindowsDesktop) {
      final metadata = await WindowsMediaMetadataReader.read(file);
      final displayName = p.basename(normalizedPath);
      final parsed = WindowsLibraryScanner.parseFileName(
        p.basenameWithoutExtension(displayName),
        isEn: isEn,
      );
      final cleanTitle =
          _nonEmptyTransferText(metadata.title) ??
          _nonEmptyTransferText(title) ??
          parsed.$2;
      final cleanArtist =
          _nonEmptyTransferText(metadata.artist) ??
          _nonEmptyTransferText(artist) ??
          parsed.$1;
      final cleanAlbum =
          _nonEmptyTransferText(metadata.album) ??
          _nonEmptyTransferText(album) ??
          (isEn ? 'Local Music' : 'موسیقی محلی');
      final resolvedDuration = metadata.durationMs > 0
          ? metadata.durationMs
          : (durationMs > 0 ? durationMs : 0);

      var candidateAudioId = WindowsLibraryScanner.stableAudioIdForPath(
        normalizedPath,
      );
      while (await _isarService.getSongByAudioId(candidateAudioId) != null) {
        candidateAudioId = candidateAudioId == -1 ? -2 : candidateAudioId - 1;
      }

      final song = SongModel.create(
        audioId: candidateAudioId,
        title: cleanTitle,
        artist: cleanArtist,
        album: cleanAlbum,
        uri: managedUri,
        duration: resolvedDuration,
        size: stat.size,
        displayName: displayName,
        isImported: false,
      );
      await _isarService.saveSongs([song]);
      return song;
    }

    final displayName = p.basename(originalFileName).trim().isNotEmpty
        ? p.basename(originalFileName).trim()
        : p.basename(normalizedPath);
    final baseName = p.basenameWithoutExtension(displayName);
    final parsed = _parseTrackName(baseName, isEn: isEn);

    final uniqueSeed = '$normalizedPath|${stat.size}';
    var candidateAudioId = -((_fnv1a32(uniqueSeed)) + 10000);
    while (await _isarService.getSongByAudioId(candidateAudioId) != null) {
      candidateAudioId--;
    }

    final cleanTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : parsed.$2;
    final cleanArtist = (artist != null && artist.trim().isNotEmpty)
        ? artist.trim()
        : parsed.$1;
    final cleanAlbum = (album != null && album.trim().isNotEmpty)
        ? album.trim()
        : (isEn ? 'Received Music' : 'آهنگ‌های دریافتی');

    final song = SongModel.create(
      audioId: candidateAudioId,
      title: cleanTitle,
      artist: cleanArtist,
      album: cleanAlbum,
      uri: managedUri,
      duration: durationMs > 0 ? durationMs : 0,
      size: stat.size,
      displayName: displayName,
      isImported: true,
    );

    await _isarService.saveSongs([song]);
    return song;
  }

  /// Resolves a library song to a readable local file for outgoing transfers.
  /// Android MediaStore content URIs are streamed to a cache file by the native
  /// media channel; Windows and file-based tracks resolve directly.
  Future<File?> resolveSongFileForTransfer(SongModel song) async {
    final rawUri = song.uri.trim();
    if (rawUri.isEmpty) return null;
    try {
      final parsed = Uri.tryParse(rawUri);
      final scheme = parsed?.scheme.toLowerCase() ?? '';
      if (scheme == 'content') {
        if (!isAndroidMobile) return null;
        final path = await _mediaChannel.invokeMethod<String>(
          'resolveAudioFileForTransfer',
          {'uri': rawUri, 'displayName': song.displayName},
        );
        if (path == null || path.trim().isEmpty) return null;
        final file = File(path);
        return file.existsSync() ? file : null;
      }
      final File file;
      if (scheme == 'file' && parsed != null) {
        file = File.fromUri(parsed);
      } else if (scheme.isEmpty) {
        file = File(rawUri);
      } else {
        return null;
      }
      return file.existsSync() ? file : null;
    } catch (_) {
      return null;
    }
  }

  String? _nonEmptyTransferText(String? value) {
    if (value == null) return null;
    final trimmed = value.replaceAll('\u0000', '').trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  int _fnv1a32(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return hash;
  }

  (String, String) _parseTrackName(String rawBaseName, {required bool isEn}) {
    final cleaned = rawBaseName.replaceAll('_', ' ').trim();
    if (cleaned.contains(' - ')) {
      final parts = cleaned.split(' - ');
      if (parts.length >= 2) {
        final artist = parts.first.trim();
        final title = parts.sublist(1).join(' - ').trim();
        if (artist.isNotEmpty && title.isNotEmpty) {
          return (artist, title);
        }
      }
    }
    return (
      isEn ? 'Unknown Artist' : 'هنرمند ناشناس',
      cleaned.isNotEmpty
          ? cleaned
          : (isEn ? 'Untitled Track' : 'آهنگ بدون نام'),
    );
  }

  bool _doesLocalAudioExist(String uriString) {
    try {
      final uri = Uri.parse(uriString);
      if (uri.scheme == 'file') {
        return File.fromUri(uri).existsSync();
      }
      if (uri.scheme.isEmpty) {
        return File(uriString).existsSync();
      }
      // Content URIs remain managed by Android MediaStore
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Verifies whether a song's file URI is still accessible before playback.
  bool isSongPlayable(SongModel song) {
    if (song.uri.trim().isEmpty) return false;
    return _doesLocalAudioExist(song.uri);
  }

  Future<void> updateSongDurationIfNeeded(int audioId, int durationMs) async {
    if (durationMs <= 0) return;
    final song = await _isarService.getSongByAudioId(audioId);
    if (song != null && song.duration <= 0) {
      song.duration = durationMs;
      await _isarService.updateSong(song);
    }
  }

  Future<List<SongModel>> getFavoriteSongs() => _isarService.getFavoriteSongs();

  Future<List<SongModel>> getRecentlyPlayedSongs({int limit = 20}) =>
      _isarService.getRecentlyPlayedSongs(limit: limit);

  Future<bool> toggleFavorite(int audioId) =>
      _isarService.toggleFavorite(audioId);

  Future<void> recordSongPlay(int audioId) =>
      _isarService.recordSongPlay(audioId);

  /// Physically deletes the song's audio file from the device first and only
  /// then removes its Isar record, album references, artwork cache and last
  /// played state. For MediaStore content URIs Android's user-authorized
  /// deletion flow is used; if the user cancels, nothing is removed.
  Future<SongDeleteOutcome> deleteSongPhysically(SongModel song) async {
    final rawUri = song.uri.trim();
    if (rawUri.isEmpty) return SongDeleteOutcome.failed;

    try {
      final parsed = Uri.tryParse(rawUri);
      final scheme = parsed?.scheme.toLowerCase() ?? '';
      if (scheme == 'content') {
        if (!Platform.isAndroid) return SongDeleteOutcome.failed;
        final response = await _mediaChannel.invokeMethod<dynamic>(
          'deleteAudioFile',
          {'uri': rawUri},
        );
        final status = response is Map ? response['status']?.toString() : null;
        if (status == 'cancelled') return SongDeleteOutcome.cancelled;
        if (status != 'deleted') return SongDeleteOutcome.failed;
      } else {
        final File file;
        if (scheme == 'file' && parsed != null) {
          file = File.fromUri(parsed);
        } else if (scheme.isEmpty) {
          file = File(rawUri);
        } else {
          return SongDeleteOutcome.failed;
        }
        if (await file.exists()) {
          await file.delete();
        }
        if (await file.exists()) return SongDeleteOutcome.failed;
      }
    } on PlatformException catch (error) {
      if (error.code == 'CANCELLED') return SongDeleteOutcome.cancelled;
      return SongDeleteOutcome.failed;
    } catch (_) {
      return SongDeleteOutcome.failed;
    }

    try {
      await _isarService.deleteSongRecordOnly(song.audioId);
      await ArtworkCache.removeSongArtwork(song.audioId);
      if (_prefs.getLastPlayedSongId() == song.audioId) {
        await _prefs.setLastPlayedSongId(null);
        await _prefs.setLastPlayedPositionMs(0);
      }
      return SongDeleteOutcome.deleted;
    } catch (_) {
      return SongDeleteOutcome.failed;
    }
  }

  /// Removes a track record from Isar and cleans up its file ONLY if it is an
  /// app-owned copy stored inside `imported_music/`.
  Future<void> removeSongFromLibrary(int audioId) async {
    final song = await _isarService.getSongByAudioId(audioId);
    if (song != null && song.isImported && song.uri.startsWith('file://')) {
      try {
        final importDir = await _getManagedImportDir();
        final file = File.fromUri(Uri.parse(song.uri));
        if (file.existsSync() &&
            p.isWithin(p.normalize(importDir.path), p.normalize(file.path))) {
          await file.delete();
        }
      } catch (_) {}
    }
    await _isarService.deleteSongRecordOnly(audioId);
  }

  Future<List<AlbumModel>> getAlbums() => _isarService.getAllAlbums();

  Future<AlbumModel?> getAlbum(int id) => _isarService.getAlbumById(id);

  Future<int> createAlbum(AlbumModel album) => _isarService.createAlbum(album);

  Future<void> updateAlbum(AlbumModel album) => _isarService.updateAlbum(album);

  Future<void> deleteAlbum(int id) => _isarService.deleteAlbum(id);

  Future<void> addSongToAlbum(int albumId, int audioId) async {
    final album = await _isarService.getAlbumById(albumId);
    if (album == null) return;
    if (!album.songIds.contains(audioId)) {
      album.songIds = [...album.songIds, audioId];
      await _isarService.updateAlbum(album);
    }
  }

  Future<List<ArtistModel>> getArtists() async {
    final songs = await _isarService.getAllSongs();
    final Map<String, List<int>> map = {};

    for (final s in songs) {
      map.putIfAbsent(s.artist, () => []).add(s.audioId);
    }

    return map.entries.map((e) {
      return ArtistModel(
        name: e.key,
        numberOfTracks: e.value.length,
        songIds: e.value,
      );
    }).toList();
  }
}
