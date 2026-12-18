import 'package:isar_community/isar.dart';

part 'album_model.g.dart';

@collection
class AlbumModel {
  Id id = Isar.autoIncrement;

  late String name;
  String? artist;
  int colorIndex = 0;
  List<int> songIds = [];
  bool isFavoriteCollection = false;
  DateTime createdAt = DateTime.now();
  DateTime updatedAt = DateTime.now();

  AlbumModel();

  AlbumModel.create({
    required this.name,
    this.artist,
    this.colorIndex = 0,
    List<int>? songIds,
    this.isFavoriteCollection = false,
  }) {
    this.songIds = songIds ?? [];
    createdAt = DateTime.now();
    updatedAt = DateTime.now();
  }
}
