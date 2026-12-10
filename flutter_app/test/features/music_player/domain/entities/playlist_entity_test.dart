import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/features/music_player/domain/entities/playlist_entity.dart';
import 'package:flutter_app/features/music_player/domain/entities/song_entity.dart';

SongEntity _song(String id, {String? cover}) => SongEntity(
  id: id,
  title: id,
  artist: 'A',
  duration: 30,
  uri: 'u',
  coverImageUrl: cover,
  isLocal: false,
);

void main() {
  test('coverUrls takes up to 4 non-null covers', () {
    final p = PlaylistEntity(
      id: 1,
      name: 'P',
      songs: [
        _song('1', cover: 'a'),
        _song('2'),
        _song('3', cover: 'b'),
        _song('4', cover: 'c'),
        _song('5', cover: 'd'),
        _song('6', cover: 'e'),
      ],
    );
    expect(p.coverUrls, ['a', 'b', 'c', 'd']);
    expect(p.totalSeconds, 180);
    expect(p.contains('2'), isTrue);
    expect(p.contains('9'), isFalse);
  });

  test('empty playlist', () {
    const p = PlaylistEntity(id: 1, name: 'P');
    expect(p.coverUrls, isEmpty);
    expect(p.totalSeconds, 0);
  });
}
