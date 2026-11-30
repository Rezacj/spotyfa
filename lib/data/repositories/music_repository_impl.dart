import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../datasources/local/audio_query_service.dart';
import '../datasources/local/isar_service.dart';
import '../models/album_model.dart';
import '../models/artist_model.dart';
import '../models/playlist_model.dart';
import '../models/song_model.dart';

final musicRepositoryProvider = Provider<MusicRepository>((ref) {
  final isarService = ref.watch(isarServiceProvider);
  final audioQueryService = ref.watch(audioQueryServiceProvider);
  return MusicRepository(isarService, audioQueryService);
});

class MusicRepository {
  final IsarService _isarService;
  final AudioQueryService _audioQueryService;

  MusicRepository(this._isarService, this._audioQueryService);

  // =============================================
  // 🎵 اسکن و ذخیره همه آهنگ‌ها با لینکینگ آلبوم/هنرمند
  // =============================================
  Future<int> scanAndSaveAllSongs() async {
    final scannedSongs = await _audioQueryService.scanAllSongsWithArtwork();

    if (scannedSongs.isEmpty) return 0;

    // First, get or create all unique albums and artists
    final albumMap = <String, AlbumModel>{};
    final artistMap = <String, ArtistModel>{};

    for (final scanned in scannedSongs) {
      final albumKey = '${scanned.songModel.album}_${scanned.songModel.artist}';
      if (!albumMap.containsKey(albumKey)) {
        final album = await _isarService.getOrCreateAlbum(
          scanned.songModel.album,
          scanned.songModel.artist,
        );
        albumMap[albumKey] = album;
      }

      if (!artistMap.containsKey(scanned.songModel.artist)) {
        final artist = await _isarService.getOrCreateArtist(scanned.songModel.artist);
        artistMap[scanned.songModel.artist] = artist;
      }
    }

    // Now save songs with albumId and artistId
    final songsToSave = <SongModel>[];
    for (final scanned in scannedSongs) {
      final albumKey = '${scanned.songModel.album}_${scanned.songModel.artist}';
      final album = albumMap[albumKey];
      final artist = artistMap[scanned.songModel.artist];

      if (album != null) {
        scanned.songModel.albumId = album.id;
      }
      if (artist != null) {
        scanned.songModel.artistId = artist.id;
      }

      songsToSave.add(scanned.songModel);
    }

    // Save all songs
    await _isarService.saveAllSongs(songsToSave);

    // Now link songs to albums and artists
    for (final scanned in scannedSongs) {
      final albumKey = '${scanned.songModel.album}_${scanned.songModel.artist}';
      final album = albumMap[albumKey];
      final artist = artistMap[scanned.songModel.artist];

      if (album != null) {
        await _isarService.linkSongToAlbum(scanned.songModel.id, album.id);
      }
      if (artist != null) {
        await _isarService.linkSongToArtist(scanned.songModel.id, artist.id);
      }
    }

    return songsToSave.length;
  }

  // =============================================
  // 📚 اسکن و ذخیره آلبوم‌ها با کاور
  // =============================================
  Future<int> scanAndSaveAllAlbums() async {
    final scannedAlbums = await _audioQueryService.scanAllAlbumsWithArtwork();

    if (scannedAlbums.isEmpty) return 0;

    final albumsToSave = <AlbumModel>[];
    for (final scanned in scannedAlbums) {
      // Check if album already exists
      final existing = await _isarService.getOrCreateAlbum(
        scanned.albumModel.name,
        scanned.albumModel.artist,
      );
      // Update artwork path if we have one
      if (scanned.artPath != null) {
        existing.artworkPath = scanned.artPath;
      }
      albumsToSave.add(existing);
    }

    await _isarService.saveAllAlbums(albumsToSave);
    return albumsToSave.length;
  }

  // =============================================
  // 🎤 اسکن و ذخیره هنرمندان با کاور
  // =============================================
  Future<int> scanAndSaveAllArtists() async {
    final scannedArtists = await _audioQueryService.scanAllArtistsWithArtwork();

    if (scannedArtists.isEmpty) return 0;

    final artistsToSave = <ArtistModel>[];
    for (final scanned in scannedArtists) {
      final existing = await _isarService.getOrCreateArtist(scanned.artistModel.name);
      if (scanned.artPath != null) {
        existing.artworkPath = scanned.artPath;
      }
      artistsToSave.add(existing);
    }

    await _isarService.saveAllArtists(artistsToSave);
    return artistsToSave.length;
  }

  // =============================================
  // 🔄 اسکن کامل با همه لینک‌ها
  // =============================================
  Future<void> rescanAll() async {
    // Order matters: albums/artists first, then songs (which links to them)
    await scanAndSaveAllAlbums();
    await scanAndSaveAllArtists();
    await scanAndSaveAllSongs();
  }

  // =============================================
  // 📚 گرفتن همه آهنگ‌ها
  // =============================================
  Future<List<SongModel>> getAllSongs() async {
    return await _isarService.getAllSongs();
  }

  // =============================================
  // 📁 گرفتن همه آلبوم‌ها
  // =============================================
  Future<List<AlbumModel>> getAllAlbums() async {
    return await _isarService.getAllAlbums();
  }

  // =============================================
  // 🎤 گرفتن همه هنرمندان
  // =============================================
  Future<List<ArtistModel>> getAllArtists() async {
    return await _isarService.getAllArtists();
  }

  // =============================================
  // 📝 گرفتن همه پلی‌لیست‌ها
  // =============================================
  Future<List<PlaylistModel>> getAllPlaylists() async {
    return await _isarService.getAllPlaylists();
  }
}