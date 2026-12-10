import '../../domain/entities/playlist_entity.dart';
import 'song_model.dart';

PlaylistEntity playlistFromJson(Map<String, dynamic> json) => PlaylistEntity(
  id: json['id'],
  name: json['name'],
  songs: [for (final s in json['songs'] as List) SongModel.fromJson(s)],
);
