import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:on_audio_query/on_audio_query.dart';

import '../../models/album_model.dart' as my;
import '../../models/artist_model.dart' as my_artist;
import '../../models/song_model.dart' as my_song;

final audioQueryServiceProvider = Provider<AudioQueryService>((ref) {
  return AudioQueryService();
});

class AudioQueryService {
  final OnAudioQuery _audioQuery;

  AudioQueryService() : _audioQuery = OnAudioQuery();

  // =============================================
  // 🎵 اسکن همه آهنگ‌ها با اطلاعات کامل
  // =============================================
  Future<List<my_song.SongModel>> scanAllSongs() async {
    try {
      final songs = await _audioQuery.querySongs(
        sortType: SongSortType.TITLE,
        orderType: OrderType.ASC_OR_SMALLER,
        uriType: UriType.EXTERNAL,
        ignoreCase: true,
      );

      return songs.map((song) {
        return my_song.SongModel()
          ..filePath = song.data
          ..title = song.title
          ..artist = song.artist ?? 'نامشخص'
          ..album = song.album ?? 'نامشخص'
          ..albumId = song.albumId // ← ذخیره albumId
          ..genre = song.genre
          ..trackNumber = song.track
          ..duration = song.duration ?? 0
          ..dateAdded = DateTime.now();
      }).toList();
    } catch (e) {
      debugPrint('Error scanning songs: $e');
      return [];
    }
  }

  // =============================================
  // 🎵 اسکن همه آهنگ‌ها با داده‌های کافر/هنرمند
  // =============================================
  Future<List<ScannedSongData>> scanAllSongsWithArtwork() async {
    try {
      final songs = await _audioQuery.querySongs(
        sortType: SongSortType.TITLE,
        orderType: OrderType.ASC_OR_SMALLER,
        uriType: UriType.EXTERNAL,
        ignoreCase: true,
      );

      return songs.map((song) {
        return ScannedSongData(
          songModel: my_song.SongModel()
            ..filePath = song.data
            ..title = song.title
            ..artist = song.artist ?? 'نامشخص'
            ..album = song.album ?? 'نامشخص'
            ..albumId = song.albumId
            ..genre = song.genre
            ..trackNumber = song.track
            ..duration = song.duration ?? 0
            ..dateAdded = DateTime.now(),
          albumArtPath: song.albumId != null ? 'album_${song.albumId}' : null,
        );
      }).toList();
    } catch (e) {
      debugPrint('Error scanning songs: $e');
      return [];
    }
  }

  // =============================================
  // 🖼️ گرفتن کاور با albumId مستقیم
  // =============================================
  Future<Uint8List?> getAlbumArtwork(int albumId) async {
    try {
      return await _audioQuery.queryArtwork(
        albumId,
        ArtworkType.ALBUM,
      );
    } catch (e) {
      debugPrint('Error getting album artwork: $e');
      return null;
    }
  }

  // =============================================
  // 🖼️ گرفتن کاور با SongModel (سریع)
  // =============================================
  Future<Uint8List?> getArtworkBySong(my_song.SongModel song) async {
    if (song.albumId != null) {
      return await getAlbumArtwork(song.albumId!);
    }
    return null;
  }

  // =============================================
  // 🖼️ گرفتن کاور هنرمند
  // =============================================
  Future<Uint8List?> getArtistArtwork(int artistId) async {
    try {
      return await _audioQuery.queryArtwork(
        artistId,
        ArtworkType.ARTIST,
      );
    } catch (e) {
      debugPrint('Error getting artist artwork: $e');
      return null;
    }
  }

  // =============================================
  // 📁 اسکن آلبوم‌ها با اطلاعات کامل
  // =============================================
  Future<List<ScannedAlbumData>> scanAllAlbumsWithArtwork() async {
    try {
      final albums = await _audioQuery.queryAlbums(
        sortType: AlbumSortType.ALBUM,
        orderType: OrderType.ASC_OR_SMALLER,
        ignoreCase: true,
      );

      return albums.map((album) {
        return ScannedAlbumData(
          albumModel: my.AlbumModel()
            ..name = album.album
            ..artist = album.artist ?? 'نامشخص'
            // Always set artworkPath - we'll try to fetch artwork when needed
            ..artworkPath = 'album_${album.id}',
          artPath: 'album_${album.id}',
        );
      }).toList();
    } catch (e) {
      debugPrint('Error scanning albums: $e');
      return [];
    }
  }

  // =============================================
  // 🎤 اسکن هنرمندان با اطلاعات کامل
  // =============================================
  Future<List<ScannedArtistData>> scanAllArtistsWithArtwork() async {
    try {
      final artists = await _audioQuery.queryArtists(
        sortType: ArtistSortType.ARTIST,
        orderType: OrderType.ASC_OR_SMALLER,
        ignoreCase: true,
      );

      return artists.map((artist) {
        return ScannedArtistData(
          artistModel: my_artist.ArtistModel()
            ..name = artist.artist
            // Always set artworkPath - we'll try to fetch artwork when needed
            ..artworkPath = 'artist_${artist.id}',
          artPath: 'artist_${artist.id}',
        );
      }).toList();
    } catch (e) {
      debugPrint('Error scanning artists: $e');
      return [];
    }
  }

  // =============================================
  // ✅ چک کردن مجوز
  // =============================================
  Future<bool> checkPermission() async {
    try {
      return await _audioQuery.permissionsStatus();
    } catch (e) {
      debugPrint('Error checking permission: $e');
      return false;
    }
  }

  Future<bool> requestPermission() async {
    try {
      return await _audioQuery.permissionsRequest();
    } catch (e) {
      debugPrint('Error requesting permission: $e');
      return false;
    }
  }
}

// =============================================
// 📦 DATA CLASSES FOR SCANNING WITH ARTWORK
// =============================================
class ScannedSongData {
  final my_song.SongModel songModel;
  final String? albumArtPath;

  ScannedSongData({required this.songModel, this.albumArtPath});
}

class ScannedAlbumData {
  final my.AlbumModel albumModel;
  final String? artPath;

  ScannedAlbumData({required this.albumModel, this.artPath});
}

class ScannedArtistData {
  final my_artist.ArtistModel artistModel;
  final String? artPath;

  ScannedArtistData({required this.artistModel, this.artPath});
}