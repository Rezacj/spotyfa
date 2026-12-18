import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:on_audio_query/on_audio_query.dart' hide SongModel;
import 'package:spotyfa/core/constants/app_constants.dart';
import 'package:spotyfa/data/models/song_model.dart';

final audioQueryServiceProvider = Provider<AudioQueryService>((ref) {
  return AudioQueryService();
});

class AudioQueryService {
  final OnAudioQuery _audioQuery = OnAudioQuery();

  OnAudioQuery get audioQuery => _audioQuery;

  Future<bool> checkAndRequestPermissions() async {
    try {
      return await _audioQuery.checkAndRequest(retryRequest: true);
    } catch (_) {
      return false;
    }
  }

  Future<List<SongModel>> queryDeviceSongs() async {
    final songs = await _audioQuery.querySongs(
      sortType: SongSortType.TITLE,
      orderType: OrderType.ASC_OR_SMALLER,
      uriType: UriType.EXTERNAL,
      ignoreCase: true,
    );

    return songs
        .where((song) {
          final hasUri = (song.uri ?? '').isNotEmpty;
          final validDuration = (song.duration ?? 0) >= 1000;
          final ext = song.fileExtension.toLowerCase();
          final supported =
              ext.isEmpty || AppConstants.supportedExtensions.contains(ext);
          return hasUri && validDuration && supported;
        })
        .map((song) {
          final rawArtist = song.artist;
          final rawAlbum = song.album;
          return SongModel.create(
            audioId: song.id,
            title: song.title.trim().isNotEmpty
                ? song.title.trim()
                : song.displayName,
            artist:
                (rawArtist != null &&
                    rawArtist.trim().isNotEmpty &&
                    rawArtist != '<unknown>')
                ? rawArtist.trim()
                : 'هنرمند ناشناس',
            album:
                (rawAlbum != null &&
                    rawAlbum.trim().isNotEmpty &&
                    rawAlbum != '<unknown>')
                ? rawAlbum.trim()
                : 'تک‌آهنگ',
            uri: song.uri ?? '',
            duration: song.duration ?? 0,
            size: song.size,
            displayName: song.displayName,
          );
        })
        .toList();
  }
}
