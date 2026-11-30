import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/datasources/local/isar_service.dart';
import '../../data/models/album_model.dart';
import '../../data/models/artist_model.dart';
import '../../data/models/playlist_model.dart';
import '../../data/models/song_model.dart';
import '../../data/repositories/music_repository_impl.dart';

// =============================================
// 🔍 SCAN PROVIDERS
// =============================================
final musicScanProvider = FutureProvider<int>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  return await repository.scanAndSaveAllSongs();
});

final rescanMusicProvider = FutureProvider.autoDispose<void>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  await repository.scanAndSaveAllSongs();
  ref.invalidate(allSongsProvider);
  ref.invalidate(allAlbumsProvider);
  ref.invalidate(allArtistsProvider);
  ref.invalidate(allPlaylistsProvider);
  ref.invalidate(favoriteSongsProvider);
  ref.invalidate(recentlyAddedProvider);
  ref.invalidate(mostPlayedProvider);
});

final fullRescanProvider = FutureProvider.autoDispose<void>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  await repository.rescanAll();
  ref.invalidate(allSongsProvider);
  ref.invalidate(allAlbumsProvider);
  ref.invalidate(allArtistsProvider);
  ref.invalidate(allPlaylistsProvider);
  ref.invalidate(favoriteSongsProvider);
  ref.invalidate(recentlyAddedProvider);
  ref.invalidate(mostPlayedProvider);
});

// =============================================
// 🎵 ALL SONGS
// =============================================
final allSongsProvider = FutureProvider<List<SongModel>>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  return await repository.getAllSongs();
});

final songCountProvider = Provider<int>((ref) {
  final songsAsync = ref.watch(allSongsProvider);
  return songsAsync.maybeWhen(
    data: (songs) => songs.length,
    orElse: () => 0,
  );
});

// =============================================
// 💿 ALL ALBUMS
// =============================================
final allAlbumsProvider = FutureProvider<List<AlbumModel>>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  return await repository.getAllAlbums();
});

final albumCountProvider = Provider<int>((ref) {
  final albumsAsync = ref.watch(allAlbumsProvider);
  return albumsAsync.maybeWhen(
    data: (albums) => albums.length,
    orElse: () => 0,
  );
});

// =============================================
// 🎤 ALL ARTISTS
// =============================================
final allArtistsProvider = FutureProvider<List<ArtistModel>>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  return await repository.getAllArtists();
});

final artistCountProvider = Provider<int>((ref) {
  final artistsAsync = ref.watch(allArtistsProvider);
  return artistsAsync.maybeWhen(
    data: (artists) => artists.length,
    orElse: () => 0,
  );
});

// =============================================
// 📝 ALL PLAYLISTS
// =============================================
final allPlaylistsProvider = FutureProvider<List<PlaylistModel>>((ref) async {
  final repository = ref.watch(musicRepositoryProvider);
  return await repository.getAllPlaylists();
});

final playlistCountProvider = Provider<int>((ref) {
  final playlistsAsync = ref.watch(allPlaylistsProvider);
  return playlistsAsync.maybeWhen(
    data: (playlists) => playlists.length,
    orElse: () => 0,
  );
});

// =============================================
// ❤️ FAVORITE SONGS
// =============================================
final favoriteSongsProvider = FutureProvider<List<SongModel>>((ref) async {
  final isarService = ref.watch(isarServiceProvider);
  return await isarService.getFavoriteSongs();
});

final favoriteCountProvider = Provider<int>((ref) {
  final favoritesAsync = ref.watch(favoriteSongsProvider);
  return favoritesAsync.maybeWhen(
    data: (songs) => songs.length,
    orElse: () => 0,
  );
});

// =============================================
// 🕐 RECENTLY ADDED SONGS
// =============================================
final recentlyAddedProvider = FutureProvider<List<SongModel>>((ref) async {
  final isarService = ref.watch(isarServiceProvider);
  return await isarService.getRecentlyAddedSongs(limit: 20);
});

// =============================================
// 🔥 MOST PLAYED SONGS
// =============================================
final mostPlayedProvider = FutureProvider<List<SongModel>>((ref) async {
  final isarService = ref.watch(isarServiceProvider);
  return await isarService.getMostPlayedSongs(limit: 20);
});

// =============================================
// 🎵 ALBUM SONGS (by albumId)
// =============================================
final albumSongsProvider = FutureProvider.family<List<SongModel>, int>((ref, albumId) async {
  final isarService = ref.watch(isarServiceProvider);
  return await isarService.getAlbumSongs(albumId);
});

// =============================================
// 🎤 ARTIST SONGS (by artistId)
// =============================================
final artistSongsProvider = FutureProvider.family<List<SongModel>, int>((ref, artistId) async {
  final isarService = ref.watch(isarServiceProvider);
  return await isarService.getArtistSongs(artistId);
});

// =============================================
// 📝 PLAYLIST SONGS (by playlistId)
// =============================================
final playlistSongsProvider = FutureProvider.family<List<SongModel>, int>((ref, playlistId) async {
  final isarService = ref.watch(isarServiceProvider);
  return await isarService.getPlaylistSongs(playlistId);
});