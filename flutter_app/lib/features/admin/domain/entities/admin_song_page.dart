import '../../../music_player/domain/entities/song_entity.dart';

/// Satu halaman daftar lagu di Kelola Lagu, beserta jumlah total hasil.
class AdminSongPage {
  final List<SongEntity> songs;
  final int total;

  const AdminSongPage({required this.songs, required this.total});
}
