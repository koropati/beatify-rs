import '../../../../core/config/app_config.dart';
import '../../domain/entities/artist_entity.dart';

ArtistEntity artistFromJson(Map<String, dynamic> json) => ArtistEntity(
  name: json['name'],
  coverImageUrl: json['cover_image_url'] == null
      ? null
      : AppConfig.fixUrl(json['cover_image_url']),
  songCount: json['song_count'],
);
