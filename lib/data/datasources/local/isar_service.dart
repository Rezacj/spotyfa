import 'package:isar/isar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../main.dart';
import '../../models/album_model.dart';
import '../../models/artist_model.dart';
import '../../models/playlist_model.dart';
import '../../models/settings_model.dart';
import '../../models/song_model.dart';

final isarServiceProvider = Provider<IsarService>((ref) {
  final isar = ref.watch(isarProvider);
  return IsarService(isar);
});

class IsarService {
  final Isar _isar;

  IsarService(this._isar);

  // =============================================
  // 🎵 SONGS
  // =============================================
  IsarCollection<SongModel> get songs => _isar.songModels;

  Future<List<SongModel>> getAllSongs() async {
    return await _isar.songModels.where().findAll();
  }

  Future<SongModel?> getSongById(int id) async {
    return await _isar.songModels.get(id);
  }

  Future<void> saveSong(SongModel song) async {
    await _isar.writeTxn(() async {
      await _isar.songModels.put(song);
    });
  }

  Future<void> saveAllSongs(List<SongModel> songs) async {
    await _isar.writeTxn(() async {
      await _isar.songModels.putAll(songs);
    });
  }

  Future<void> deleteSong(int id) async {
    await _isar.writeTxn(() async {
      await _isar.songModels.delete(id);
    });
  }

  // =============================================
  // 📁 PLAYLISTS
  // =============================================
  IsarCollection<PlaylistModel> get playlists => _isar.playlistModels;

  Future<List<PlaylistModel>> getAllPlaylists() async {
    return await _isar.playlistModels.where().findAll();
  }

  Future<PlaylistModel?> getPlaylistById(int id) async {
    return await _isar.playlistModels.get(id);
  }

  Future<void> savePlaylist(PlaylistModel playlist) async {
    await _isar.writeTxn(() async {
      await _isar.playlistModels.put(playlist);
    });
  }

  Future<void> deletePlaylist(int id) async {
    await _isar.writeTxn(() async {
      await _isar.playlistModels.delete(id);
    });
  }

  // =============================================
  // 💿 ALBUMS
  // =============================================
  IsarCollection<AlbumModel> get albums => _isar.albumModels;

  Future<List<AlbumModel>> getAllAlbums() async {
    return await _isar.albumModels.where().findAll();
  }

  Future<void> saveAlbum(AlbumModel album) async {
    await _isar.writeTxn(() async {
      await _isar.albumModels.put(album);
    });
  }

  Future<void> saveAllAlbums(List<AlbumModel> albums) async {
    await _isar.writeTxn(() async {
      await _isar.albumModels.putAll(albums);
    });
  }

  // =============================================
  // 🎤 ARTISTS
  // =============================================
  IsarCollection<ArtistModel> get artists => _isar.artistModels;

  Future<List<ArtistModel>> getAllArtists() async {
    return await _isar.artistModels.where().findAll();
  }

  Future<void> saveArtist(ArtistModel artist) async {
    await _isar.writeTxn(() async {
      await _isar.artistModels.put(artist);
    });
  }

  Future<void> saveAllArtists(List<ArtistModel> artists) async {
    await _isar.writeTxn(() async {
      await _isar.artistModels.putAll(artists);
    });
  }

  // =============================================
  // ⚙️ SETTINGS
  // =============================================
  Future<SettingsModel?> getSettings() async {
    final settings = await _isar.settingsModels.where().findFirst();
    if (settings == null) {
      final newSettings = SettingsModel();
      await _isar.writeTxn(() async {
        await _isar.settingsModels.put(newSettings);
      });
      return newSettings;
    }
    return settings;
  }

  Future<void> saveSettings(SettingsModel settings) async {
    await _isar.writeTxn(() async {
      await _isar.settingsModels.put(settings);
    });
  }

  // =============================================
  // 🗑️ CLOSE
  // =============================================
  Future<void> close() async {
    await _isar.close();
  }

  // اضافه کردن آهنگ به آلبوم
  Future<void> addSongToAlbum(int albumId, int songId) async {
    await _isar.writeTxn(() async {
      final album = await _isar.albumModels.get(albumId);
      final song = await _isar.songModels.get(songId);
      if (album != null && song != null) {
        album.songs.add(song);
        await album.songs.save();
      }
    });
  }

  // =============================================
  // ❤️ آهنگ‌های مورد علاقه
  // =============================================
  Future<List<SongModel>> getFavoriteSongs() async {
    return await _isar.songModels.where().isFavoriteEqualTo(true).findAll();
  }

  // =============================================
  // 🗑️ حذف آهنگ از آلبوم
  // =============================================
  Future<void> removeSongFromAlbum(int albumId, int songId) async {
    await _isar.writeTxn(() async {
      final album = await _isar.albumModels.get(albumId);
      final song = await _isar.songModels.get(songId);
      if (album != null && song != null) {
        album.songs.remove(song);
        await album.songs.save();
      }
    });
  }

  // گرفتن آهنگ‌های یک آلبوم
  Future<List<SongModel>> getAlbumSongs(int albumId) async {
    final album = await _isar.albumModels.get(albumId);
    if (album == null) return [];

    await album.songs.load();
    return album.songs.toList();
  }

  // =============================================
  // 🎤 ARTIST SONGS
  // =============================================
  Future<List<SongModel>> getArtistSongs(int artistId) async {
    final artist = await _isar.artistModels.get(artistId);
    if (artist == null) return [];

    await artist.songs.load();
    return artist.songs.toList();
  }

  // =============================================
  // 📝 PLAYLIST SONGS
  // =============================================
  Future<List<SongModel>> getPlaylistSongs(int playlistId) async {
    final playlist = await _isar.playlistModels.get(playlistId);
    if (playlist == null) return [];

    await playlist.songs.load();
    return playlist.songs.toList();
  }

  // =============================================
  // 🕐 RECENTLY ADDED SONGS
  // =============================================
  Future<List<SongModel>> getRecentlyAddedSongs({int limit = 20}) async {
    return await _isar.songModels
        .where()
        .sortByDateAddedDesc()
        .limit(limit)
        .findAll();
  }

  // =============================================
  // 🔥 MOST PLAYED SONGS
  // =============================================
  Future<List<SongModel>> getMostPlayedSongs({int limit = 20}) async {
    return await _isar.songModels
        .where()
        .sortByPlayCountDesc()
        .limit(limit)
        .findAll();
  }

  // =============================================
  // 🔗 LINKING HELPERS
  // =============================================
  Future<void> linkSongToAlbum(int songId, int albumId) async {
    await _isar.writeTxn(() async {
      final album = await _isar.albumModels.get(albumId);
      final song = await _isar.songModels.get(songId);
      if (album != null && song != null) {
        album.songs.add(song);
        await album.songs.save();
        // Also set albumId on song for quick access
        song.albumId = albumId;
        await _isar.songModels.put(song);
      }
    });
  }

  Future<void> linkSongToArtist(int songId, int artistId) async {
    await _isar.writeTxn(() async {
      final artist = await _isar.artistModels.get(artistId);
      final song = await _isar.songModels.get(songId);
      if (artist != null && song != null) {
        artist.songs.add(song);
        await artist.songs.save();
      }
    });
  }

  // =============================================
  // 📦 GET OR CREATE ALBUM/ARTIST
  // =============================================
  Future<AlbumModel> getOrCreateAlbum(String name, String artist) async {
    final existing = await _isar.albumModels
        .filter()
        .nameEqualTo(name)
        .artistEqualTo(artist)
        .findFirst();

    if (existing != null) return existing;

    final newAlbum = AlbumModel()
      ..name = name
      ..artist = artist;

    await _isar.writeTxn(() async {
      await _isar.albumModels.put(newAlbum);
    });
    return newAlbum;
  }

  Future<ArtistModel> getOrCreateArtist(String name) async {
    final existing = await _isar.artistModels
        .filter()
        .nameEqualTo(name)
        .findFirst();

    if (existing != null) return existing;

    final newArtist = ArtistModel()..name = name;

    await _isar.writeTxn(() async {
      await _isar.artistModels.put(newArtist);
    });
    return newArtist;
  }
}
