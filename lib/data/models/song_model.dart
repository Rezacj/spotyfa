import 'package:isar/isar.dart';

part 'song_model.g.dart';

@collection
class SongModel {
  Id id = Isar.autoIncrement;

  @Index(unique: true, replace: true)
  late String filePath;

  late String title;
  late String artist;
  late String album;

  int? albumId; // Isar album ID (local DB)
  int? mediaStoreAlbumId; // MediaStore album ID (for artwork fetching)
  int? artistId; // ← اضافه شد برای لینک به هنرمند
  String? albumArtPath;
  String? genre;
  int? trackNumber;

  late int duration;

  @Index()
  late DateTime dateAdded;

  @Index()
  bool isFavorite = false;

  @Index()
  int playCount = 0;

  DateTime? lastPlayed;
}