import 'album_entity.dart';
import 'artist_entity.dart';
import 'song_entity.dart';

/// Beranda personal dari server: statistik dengar + rekomendasi lagu, mix,
/// artis, dan album (semuanya dihitung dari statistik dengar user).
class HomeFeedEntity {
  final ListeningStats stats;
  final List<HomeSection> sections;
  final List<ArtistEntity> artists;
  final List<AlbumEntity> albums;

  const HomeFeedEntity({
    required this.stats,
    required this.sections,
    this.artists = const [],
    this.albums = const [],
  });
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
  /// for_you, top, recent, artist_mix, genre_mix, trending.
  final String key;
  final String title;
  final List<SongEntity> songs;

  const HomeSection({
    required this.key,
    required this.title,
    required this.songs,
  });

  /// Seksi mix (tampil sebagai kartu playlist, bukan deretan lagu).
  bool get isMix => key.endsWith('_mix');
}
