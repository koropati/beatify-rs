/// Artis dari server (`GET /api/artists`); lagunya dimuat terpisah.
class ArtistEntity {
  final String name;

  /// Foto artis (diisi admin), atau cover lagu pertamanya.
  final String? coverImageUrl;
  final int songCount;
  final String? backdropUrl;
  final String? description;

  const ArtistEntity({
    required this.name,
    required this.coverImageUrl,
    required this.songCount,
    this.backdropUrl,
    this.description,
  });
}

/// File gambar yang akan diunggah (nama + isi), dari pemilih file.
typedef UploadImage = ({String name, List<int> bytes});
