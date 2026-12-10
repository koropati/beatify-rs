import '../../../../core/config/app_config.dart';
import '../../domain/entities/artist_entity.dart';

String? _url(Object? v) => v == null ? null : AppConfig.fixUrl(v as String);

ArtistEntity artistFromJson(Map<String, dynamic> json) => ArtistEntity(
  name: json['name'],
  coverImageUrl: _url(json['cover_image_url']),
  songCount: json['song_count'],
  backdropUrl: _url(json['backdrop_url']),
  description: json['description'],
);
