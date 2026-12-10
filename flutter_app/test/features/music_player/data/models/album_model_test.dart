import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/features/music_player/data/models/album_model.dart';

void main() {
  test('albumFromJson parses fields and fixes cover URL', () {
    final a = albumFromJson({
      'name': 'Pantai',
      'artist': 'Nusa',
      'song_count': 3,
      'total_seconds': 15,
      'cover_image_url': 'http://localhost:8000/api/image/c.webp',
    });
    expect(
      (a.name, a.artist, a.songCount, a.totalSeconds),
      ('Pantai', 'Nusa', 3, 15),
    );
    expect(
      a.coverImageUrl,
      'https://beatify-api.satriakode.web.id/api/image/c.webp',
    );
    final b = albumFromJson({
      'name': 'X',
      'artist': 'Y',
      'song_count': 1,
      'total_seconds': 0,
      'cover_image_url': null,
    });
    expect(b.coverImageUrl, isNull);
  });
}
