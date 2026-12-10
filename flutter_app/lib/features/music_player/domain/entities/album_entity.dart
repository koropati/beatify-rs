/// Ringkasan album dari server (`GET /api/albums`); lagunya dimuat terpisah.
class AlbumEntity {
  final String name;
  final String artist;
  final String? coverImageUrl;
  final int songCount;
  final int totalSeconds;

  const AlbumEntity({
    required this.name,
    required this.artist,
    required this.coverImageUrl,
    required this.songCount,
    required this.totalSeconds,
  });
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
