import '../../../../core/config/app_config.dart';
import '../../domain/entities/album_entity.dart';

AlbumEntity albumFromJson(Map<String, dynamic> json) => AlbumEntity(
  name: json['name'],
  artist: json['artist'],
  coverImageUrl: json['cover_image_url'] == null
      ? null
      : AppConfig.fixUrl(json['cover_image_url']),
  songCount: json['song_count'],
  totalSeconds: json['total_seconds'],
);
