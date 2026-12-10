import 'song_entity.dart';

/// Playlist milik user di server (`GET /api/playlists`), lengkap dengan lagunya.
class PlaylistEntity {
  final int id;
  final String name;
  final List<SongEntity> songs;

  const PlaylistEntity({
    required this.id,
    required this.name,
    this.songs = const [],
  });

  /// Cover maksimal 4 lagu pertama (mosaik sampul playlist).
  List<String> get coverUrls =>
      songs.map((s) => s.coverImageUrl).whereType<String>().take(4).toList();

  int get totalSeconds => songs.fold(0, (sum, s) => sum + s.duration);

  bool contains(String songId) => songs.any((s) => s.id == songId);
}
