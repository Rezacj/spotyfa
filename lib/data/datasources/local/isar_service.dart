import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_community/isar.dart';
import 'package:path_provider/path_provider.dart';
import 'package:spotyfa/data/models/album_model.dart';
import 'package:spotyfa/data/models/song_model.dart';

final isarServiceProvider = Provider<IsarService>((ref) {
  throw UnimplementedError();
});

class IsarService {
  Isar? _isar;

  Isar get isar {
    final instance = _isar;
    if (instance == null || !instance.isOpen) {
      throw StateError('IsarService has not been initialized.');
    }
    return instance;
  }

  Future<void> init() async {
    if (_isar != null && _isar!.isOpen) return;
    final dir = await getApplicationDocumentsDirectory();
    _isar = await Isar.open(
      [SongModelSchema, AlbumModelSchema],
      directory: dir.path,
      inspector: false,
    );
  }

  Future<void> close() async {
    if (_isar != null && _isar!.isOpen) {
      await _isar!.close();
      _isar = null;
    }
  }

  // Songs
  Future<List<SongModel>> getAllSongs() async {
    return await isar.songModels.where().sortByTitle().findAll();
  }

  Future<SongModel?> getSongByAudioId(int audioId) async {
    return await isar.songModels.filter().audioIdEqualTo(audioId).findFirst();
  }

  Future<SongModel?> getSongByUri(String uri) async {
    return await isar.songModels.filter().uriEqualTo(uri).findFirst();
  }

  Future<void> saveSongs(List<SongModel> songs) async {
    if (songs.isEmpty) return;
    await isar.writeTxn(() async {
      await isar.songModels.putAll(songs);
    });
  }

  /// Synchronizes scanned device songs and removes stale MediaStore or missing
  /// imported entries inside one atomic write transaction.
  Future<void> syncSongsAtomically({
    required List<SongModel> songsToUpsert,
    required List<Id> staleSongIds,
    required Set<int> validAudioIds,
  }) async {
    await isar.writeTxn(() async {
      if (staleSongIds.isNotEmpty) {
        await isar.songModels.deleteAll(staleSongIds);
      }
      if (songsToUpsert.isNotEmpty) {
        await isar.songModels.putAll(songsToUpsert);
      }

      // Clean orphaned song IDs from user albums without touching valid entries
      if (staleSongIds.isNotEmpty) {
        final albums = await isar.albumModels.where().findAll();
        for (final album in albums) {
          final filtered = album.songIds
              .where((id) => validAudioIds.contains(id))
              .toList();
          if (filtered.length != album.songIds.length) {
            album.songIds = filtered;
            album.updatedAt = DateTime.now();
            await isar.albumModels.put(album);
          }
        }
      }
    });
  }

  Future<void> updateSong(SongModel song) async {
    await isar.writeTxn(() async {
      await isar.songModels.put(song);
    });
  }

  Future<bool> toggleFavorite(int audioId) async {
    final song = await getSongByAudioId(audioId);
    if (song == null) return false;
    song.isFavorite = !song.isFavorite;
    await isar.writeTxn(() async {
      await isar.songModels.put(song);
    });
    return song.isFavorite;
  }

  Future<void> recordSongPlay(int audioId) async {
    final song = await getSongByAudioId(audioId);
    if (song == null) return;
    song.playCount += 1;
    song.lastPlayed = DateTime.now();
    await isar.writeTxn(() async {
      await isar.songModels.put(song);
    });
  }

  Future<List<SongModel>> getFavoriteSongs() async {
    return await isar.songModels
        .filter()
        .isFavoriteEqualTo(true)
        .sortByTitle()
        .findAll();
  }

  Future<List<SongModel>> getRecentlyPlayedSongs({int limit = 20}) async {
    return await isar.songModels
        .filter()
        .lastPlayedIsNotNull()
        .sortByLastPlayedDesc()
        .limit(limit)
        .findAll();
  }

  Future<void> deleteSongRecordOnly(int audioId) async {
    final song = await getSongByAudioId(audioId);
    if (song == null) return;
    await isar.writeTxn(() async {
      await isar.songModels.delete(song.id);
      final albums = await isar.albumModels.where().findAll();
      for (final album in albums) {
        if (album.songIds.contains(audioId)) {
          album.songIds = album.songIds.where((id) => id != audioId).toList();
          album.updatedAt = DateTime.now();
          await isar.albumModels.put(album);
        }
      }
    });
  }

  // Albums
  Future<List<AlbumModel>> getAllAlbums() async {
    return await isar.albumModels.where().sortByCreatedAtDesc().findAll();
  }

  Future<AlbumModel?> getAlbumById(int id) async {
    return await isar.albumModels.get(id);
  }

  Future<int> createAlbum(AlbumModel album) async {
    return await isar.writeTxn(() async {
      return await isar.albumModels.put(album);
    });
  }

  Future<void> updateAlbum(AlbumModel album) async {
    album.updatedAt = DateTime.now();
    await isar.writeTxn(() async {
      await isar.albumModels.put(album);
    });
  }

  Future<void> deleteAlbum(int id) async {
    await isar.writeTxn(() async {
      await isar.albumModels.delete(id);
    });
  }

  Future<void> clearAll() async {
    await isar.writeTxn(() async {
      await isar.songModels.clear();
      await isar.albumModels.clear();
    });
  }
}
