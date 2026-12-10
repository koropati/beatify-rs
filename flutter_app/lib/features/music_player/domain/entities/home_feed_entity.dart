import 'song_entity.dart';

/// Beranda personal dari server: statistik dengar + seksi rekomendasi.
class HomeFeedEntity {
  final ListeningStats stats;
  final List<HomeSection> sections;

  const HomeFeedEntity({required this.stats, required this.sections});
}

class ListeningStats {
  final int totalPlays;
  final int totalSeconds;
  final List<NamedCount> topArtists;
  final List<NamedCount> topGenres;

  const ListeningStats({
    required this.totalPlays,
    required this.totalSeconds,
    required this.topArtists,
    required this.topGenres,
  });
}

class NamedCount {
  final String name;
  final int plays;

  const NamedCount(this.name, this.plays);
}

class HomeSection {
  /// for_you, top, recent, genre_mix, trending.
  final String key;
  final String title;
  final List<SongEntity> songs;

  const HomeSection({
    required this.key,
    required this.title,
    required this.songs,
  });
}
