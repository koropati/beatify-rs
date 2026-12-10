import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/features/music_player/domain/entities/album_entity.dart';
import 'package:flutter_app/features/music_player/domain/entities/song_entity.dart';

SongEntity song(
  String id, {
  String? album,
  String artist = 'A',
  String? cover,
  int d = 60,
}) => SongEntity(
  id: id,
  title: 'T$id',
  artist: artist,
  album: album,
  duration: d,
  uri: 'u$id',
  coverImageUrl: cover,
  isLocal: false,
);

void main() {
  group('AlbumEntity.group', () {
    test(
      'groups by album, skips empty, picks first cover and shared artist',
      () {
        final albums = AlbumEntity.group([
          song('1', album: 'X'),
          song('2'),
          song('3', album: '  '),
          song('4', album: 'Y', artist: 'B', cover: 'c4'),
          song('5', album: 'X', cover: 'c5', d: 30),
          song('6', album: 'Y', artist: 'C'),
        ]);
        expect(albums.map((a) => a.name), ['X', 'Y']);
        final x = albums.first;
        expect(x.songs.map((s) => s.id), ['1', '5']);
        expect((x.artist, x.coverImageUrl, x.totalSeconds), ('A', 'c5', 90));
        expect(
          (albums[1].artist, albums[1].coverImageUrl),
          ('Various Artists', 'c4'),
        );
      },
    );

    test('album without any cover has null cover', () {
      expect(
        AlbumEntity.group([song('1', album: 'Z')]).single.coverImageUrl,
        isNull,
      );
    });
  });

  test('isSupportedAudio', () {
    expect(isSupportedAudio('a.mp3'), isTrue);
    expect(isSupportedAudio('B.OPUS'), isTrue);
    expect(isSupportedAudio('c.wav'), isFalse);
    expect(isSupportedAudio('.opus'), isFalse);
    expect(isSupportedAudio('opus'), isFalse);
  });

  test('titleFromFileName', () {
    expect(titleFromFileName('03 - My_Song.opus'), 'My Song');
    expect(titleFromFileName('1. Intro.mp3'), 'Intro');
    expect(titleFromFileName('12 Track.mp3'), 'Track');
    expect(titleFromFileName('1999 Song.mp3'), '1999 Song');
    expect(titleFromFileName('Plain.mp3'), 'Plain');
    expect(titleFromFileName('07.mp3'), '07');
    expect(titleFromFileName('noext'), 'noext');
  });
}
