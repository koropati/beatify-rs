/// Ringkasan artis dari server (`GET /api/artists`); lagunya dimuat terpisah.
class ArtistEntity {
  final String name;
  final String? coverImageUrl;
  final int songCount;

  const ArtistEntity({
    required this.name,
    required this.coverImageUrl,
    required this.songCount,
  });
}
