class SongEntity {
  final String id;
  final String title;
  final String artist;
  final String? album;
  final String? genre;
  final int duration;
  final String uri; // Local path or remote URL
  final String? coverImageUrl;
  final String? coverImagePath; // Local cover file path (user override)
  final bool isLocal;

  SongEntity({
    required this.id,
    required this.title,
    required this.artist,
    this.album,
    this.genre,
    required this.duration,
    required this.uri,
    this.coverImageUrl,
    this.coverImagePath,
    required this.isLocal,
  });

  /// Genre lagu; server menyimpan beberapa genre dipisah koma ("Indie, Pop").
  List<String> get genres => [
    for (final g in (genre ?? '').split(','))
      if (g.trim().isNotEmpty) g.trim(),
  ];
}
