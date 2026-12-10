import 'song_entity.dart';

class AlbumEntity {
  final String name;
  final String artist;
  final String? coverImageUrl;
  final List<SongEntity> songs;

  const AlbumEntity({
    required this.name,
    required this.artist,
    required this.coverImageUrl,
    required this.songs,
  });

  int get totalSeconds => songs.fold(0, (sum, s) => sum + s.duration);

  /// Kelompokkan lagu per nama album (urutan kemunculan dipertahankan).
  /// Lagu tanpa album dilewati; cover = cover pertama yang ada; artis = artis
  /// lagu pertama, atau "Various Artists" bila berbeda-beda.
  static List<AlbumEntity> group(List<SongEntity> songs) {
    final byName = <String, List<SongEntity>>{};
    for (final s in songs) {
      final name = s.album?.trim() ?? '';
      if (name.isNotEmpty) byName.putIfAbsent(name, () => []).add(s);
    }
    return [
      for (final MapEntry(key: name, value: list) in byName.entries)
        AlbumEntity(
          name: name,
          artist: list.every((s) => s.artist == list.first.artist)
              ? list.first.artist
              : 'Various Artists',
          coverImageUrl: list
              .map((s) => s.coverImageUrl)
              .firstWhere((c) => c != null, orElse: () => null),
          songs: list,
        ),
    ];
  }
}

/// Ekstensi audio yang diterima server.
const supportedAudioExtensions = ['mp3', 'opus'];

bool isSupportedAudio(String fileName) {
  final dot = fileName.lastIndexOf('.');
  return dot > 0 &&
      supportedAudioExtensions.contains(
        fileName.substring(dot + 1).toLowerCase(),
      );
}

/// "03 - My_Song.opus" → "My Song". Nomor trek di depan dibuang (tapi "1999 Song" tetap).
String titleFromFileName(String fileName) {
  final dot = fileName.lastIndexOf('.');
  final stem = (dot > 0 ? fileName.substring(0, dot) : fileName)
      .replaceAll('_', ' ')
      .trim();
  final title = stem
      .replaceFirst(RegExp(r'^\d{1,3}(?!\d)(?:\s*[-.)]\s*|\s+)'), '')
      .trim();
  return title.isEmpty ? stem : title;
}
