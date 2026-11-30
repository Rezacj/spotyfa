# SpotyFa - Fix & Complete Tasks

## 1. IsarService - Missing Queries & Linking
- [x] Add `getArtistSongs(int artistId)` 
- [x] Add `getPlaylistSongs(int playlistId)`
- [x] Add `getRecentlyAddedSongs({int limit = 20})`
- [x] Add `getMostPlayedSongs({int limit = 20})`
- [x] Add `linkSongToAlbum(int songId, int albumId)`
- [x] Add `linkSongToArtist(int songId, int artistId)`
- [x] Add `getOrCreateAlbum(String name, String artist)` - create album if not exists
- [x] Add `getOrCreateArtist(String name)` - create artist if not exists
- [x] Fix `getAlbumSongs` to properly load links

## 2. AudioQueryService - Enhanced Scanning
- [x] Add album art path to songs during scan
- [x] Add artist cover path
- [x] Add album cover path
- [x] Return albumId from scan for linking

## 3. MusicRepositoryImpl - Complete Scan Logic
- [x] Complete `scanAndSaveAllSongs()` with album/artist linking
- [x] Add `scanAndSaveAllAlbums()` with linking
- [x] Add `scanAndSaveAllArtists()` with linking
- [x] Add `rescanAll()` to handle updates

## 4. AudioPlayerService - Fix audio_service Integration
- [ ] Ensure audio_handler initialization completes properly
- [ ] Handle handler initialization failure gracefully
- [ ] Add proper disposal

## 5. PlayerProviders - Missing Features
- [x] Add `PlaybackSource.playlist` enum
- [x] Add `playPlaylist()` method
- [x] Add `restoreLastSession()` for continueLastPlayback
- [x] Track playCount and lastPlayed when song starts
- [x] Update playCount/lastPlayed in Isar

## 6. MiniPlayer - Add Progress Bar
- [x] Uncomment and implement progress bar
- [x] Style to match design

## 7. Providers - Add Missing Providers
- [x] Add `albumSongsProvider(int albumId)` 
- [x] Add `artistSongsProvider(int artistId)`
- [x] Add `playlistSongsProvider(int playlistId)`
- [x] Add `recentlyAddedProvider`
- [x] Add `mostPlayedProvider`
- [x] Add `allAlbumsProvider`
- [x] Add `allArtistsProvider`
- [x] Add `allPlaylistsProvider`

## 8. HomeScreen - Fix Race Conditions
- [ ] Fix artwork loading race condition (multiple FutureBuilders)

## 9. SettingsScreen - Fix Rescan
- [ ] Fix rescan to invalidate all related providers

## 10. Navigation Flow - Verify Complete
- [ ] Splash → Onboarding → Permission → Loading → MainShell
- [ ] NowPlayingScreen push/pop works
- [ ] MiniPlayer tap opens NowPlayingScreen