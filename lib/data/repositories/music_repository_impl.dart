import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:spotyfa/core/constants/app_constants.dart';
import 'package:spotyfa/data/datasources/local/audio_query_service.dart';
import 'package:spotyfa/data/datasources/local/isar_service.dart';
import 'package:spotyfa/data/datasources/local/shared_prefs_service.dart';
import 'package:spotyfa/data/models/album_model.dart';
import 'package:spotyfa/data/models/artist_model.dart';
import 'package:spotyfa/data/models/song_model.dart';

final musicRepositoryProvider = Provider<MusicRepositoryImpl>((ref) {
  final isar = ref.watch(isarServiceProvider);
  final audioQuery = ref.watch(audioQueryServiceProvider);
  final prefs = ref.watch(sharedPrefsServiceProvider);
  return MusicRepositoryImpl(isar, audioQuery, prefs);
});

class MusicRepositoryImpl {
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
  Future<List<SongModel>> syncDeviceSongs({bool force = false}) async {
    if (_isRescanning) {
      return await _isarService.getAllSongs();
    }
    _isRescanning = true;

    try {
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
      if (ext.isNotEmpty && !AppConstants.supportedExtensions.contains(ext)) {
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
      final importedSong = SongModel.create(
        audioId: stableAudioId,
        title: parsed.$2,
        artist: parsed.$1,
        album: isEn ? 'Imported Music' : 'فایل‌های افزوده‌شده',
        uri: managedUri,
        duration: 0,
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

  /// Registers a verified audio file already committed atomically into
  /// `imported_music/` into the local Isar database. Does not touch existing
  /// favorites or playlists.
  Future<SongModel> registerTransferredAudioFile({
    required File file,
    required String originalFileName,
    String? title,
    String? artist,
    String? album,
    int durationMs = 0,
  }) async {
    final importDir = await _getManagedImportDir();
    final normalizedPath = p.normalize(file.path);
    final normalizedImport = p.normalize(importDir.path);
    if (!p.isWithin(normalizedImport, normalizedPath)) {
      throw ArgumentError(
        'Transferred file must reside inside imported_music.',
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
