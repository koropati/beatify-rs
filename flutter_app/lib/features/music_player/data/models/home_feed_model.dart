import '../../domain/entities/home_feed_entity.dart';
import 'song_model.dart';

/// Parser respons `GET /api/me/home`.
HomeFeedEntity homeFeedFromJson(Map<String, dynamic> json) {
  final stats = json['stats'] as Map<String, dynamic>;
  List<NamedCount> named(String key) => [
    for (final n in stats[key] as List) NamedCount(n['name'], n['plays']),
  ];
  return HomeFeedEntity(
    stats: ListeningStats(
      totalPlays: stats['total_plays'],
      totalSeconds: stats['total_seconds'],
      topArtists: named('top_artists'),
      topGenres: named('top_genres'),
    ),
    sections: [
      for (final s in json['sections'] as List)
        HomeSection(
          key: s['key'],
          title: s['title'],
          songs: [
            for (final song in s['songs'] as List) SongModel.fromJson(song),
          ],
        ),
    ],
  );
}
