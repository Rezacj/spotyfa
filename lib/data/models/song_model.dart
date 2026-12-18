import 'package:isar_community/isar.dart';

part 'song_model.g.dart';

@collection
class SongModel {
  Id id = Isar.autoIncrement;

  @Index(unique: true, replace: true)
  late int audioId;

  late String title;
  late String artist;
  late String album;
  late String uri;
  late int duration;
  late int size;
  late String displayName;

  bool isFavorite = false;
  bool isImported = false;
  int playCount = 0;
  DateTime? lastPlayed;
  DateTime addedAt = DateTime.now();

  SongModel();

  SongModel.create({
    required this.audioId,
    required this.title,
    required this.artist,
    required this.album,
    required this.uri,
    required this.duration,
    required this.size,
    required this.displayName,
    this.isFavorite = false,
    this.isImported = false,
  });
}
