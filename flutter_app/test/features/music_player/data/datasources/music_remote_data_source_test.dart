import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/music_player/data/datasources/music_remote_data_source.dart';
import '../../../../mocks.mocks.dart';

Response<dynamic> _resp(int code, [dynamic data]) => Response(
  requestOptions: RequestOptions(path: '/'),
  statusCode: code,
  data: data,
);

Map<String, dynamic> _uploadedJson() => {
  'id': 42,
  'title': 'Song',
  'artist': 'Artist',
  'album': 'Album',
  'duration': 100,
  'file_url': 'http://localhost:8000/api/songs/stream/42',
  'cover_image_url': null,
};

void main() {
  late MockDio dio;
  late MusicRemoteDataSourceImpl ds;
  late Directory tmpDir;
  late String audioPath;
  late String coverPath;

  setUp(() async {
    dio = MockDio();
    ds = MusicRemoteDataSourceImpl(dio: dio);
    tmpDir = await Directory.systemTemp.createTemp('beatify_test');
    audioPath = '${tmpDir.path}/song.mp3';
    coverPath = '${tmpDir.path}/cover.jpg';
    await File(audioPath).writeAsBytes([0, 1, 2, 3]);
    await File(coverPath).writeAsBytes([4, 5, 6, 7]);
  });

  tearDown(() async {
    if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
  });

  test('getHomeFeed parses /me/home', () async {
    when(dio.get('/me/home')).thenAnswer(
      (_) async => _resp(200, {
        'stats': {
          'total_plays': 1,
          'total_seconds': 5,
          'top_artists': [],
          'top_genres': [],
        },
        'sections': [],
        'artists': [],
        'albums': [],
      }),
    );
    final feed = await ds.getHomeFeed();
    expect(feed.stats.totalPlays, 1);
  });

  test('recordPlay posts to /songs/{id}/play', () async {
    when(dio.post('/songs/9/play')).thenAnswer((_) async => _resp(200));
    await ds.recordPlay('9');
    verify(dio.post('/songs/9/play')).called(1);
  });

  test('getSongsPage sends paging and trimmed query', () async {
    when(
      dio.get('/songs', queryParameters: anyNamed('queryParameters')),
    ).thenAnswer((_) async => _resp(200, [_uploadedJson()]));
    final songs = await ds.getSongsPage(skip: 30, limit: 30, query: ' rock ');
    expect(songs.single.id, '42');
    expect(
      verify(
        dio.get('/songs', queryParameters: captureAnyNamed('queryParameters')),
      ).captured.single,
      {'skip': 30, 'limit': 30, 'q': 'rock'},
    );
  });

  test('getAlbumsPage omits empty query and parses albums', () async {
    when(
      dio.get('/albums', queryParameters: anyNamed('queryParameters')),
    ).thenAnswer(
      (_) async => _resp(200, [
        {
          'name': 'Pantai',
          'artist': 'Nusa',
          'song_count': 3,
          'total_seconds': 15,
          'cover_image_url': null,
        },
      ]),
    );
    final albums = await ds.getAlbumsPage(skip: 0, limit: 24);
    expect(albums.single.songCount, 3);
    expect(
      verify(
        dio.get('/albums', queryParameters: captureAnyNamed('queryParameters')),
      ).captured.single,
      {'skip': 0, 'limit': 24},
    );
  });

  test('getAlbumSongs queries by album name', () async {
    when(
      dio.get('/albums/songs', queryParameters: {'name': 'Pantai'}),
    ).thenAnswer((_) async => _resp(200, [_uploadedJson()]));
    expect((await ds.getAlbumSongs('Pantai')).single.title, 'Song');
  });

  test('getOnlineSongs returns parsed songs on 200', () async {
    when(dio.get(any)).thenAnswer(
      (_) async => _resp(200, [
        {
          'id': 1,
          'title': 'Song',
          'artist': 'Artist',
          'album': null,
          'duration': 100,
          'file_url': 'http://localhost:8000/api/songs/stream/1',
          'cover_image_url': null,
        },
      ]),
    );

    final songs = await ds.getOnlineSongs();
    expect(songs.length, 1);
    expect(songs.first.title, 'Song');
    expect(songs.first.isLocal, false);
  });

  test('getOnlineSongs returns empty list on empty 200', () async {
    when(dio.get(any)).thenAnswer((_) async => _resp(200, []));
    expect(await ds.getOnlineSongs(), isEmpty);
  });

  test('getOnlineSongs throws on non-200', () async {
    when(dio.get(any)).thenAnswer((_) async => _resp(500));
    expect(() => ds.getOnlineSongs(), throwsA(isA<Exception>()));
  });

  test('getOnlineSongs throws when dio throws', () async {
    when(dio.get(any)).thenThrow(Exception('network down'));
    expect(() => ds.getOnlineSongs(), throwsA(isA<Exception>()));
  });

  test('uploadSong returns parsed song on 200 with album and cover', () async {
    when(
      dio.post(any, data: anyNamed('data')),
    ).thenAnswer((_) async => _resp(200, _uploadedJson()));

    final song = await ds.uploadSong(
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
      filePath: audioPath,
      coverImagePath: coverPath,
    );

    expect(song.id, '42');
    expect(song.title, 'Song');
    expect(song.isLocal, false);
  });

  test('uploadSong works without album and cover', () async {
    when(
      dio.post(any, data: anyNamed('data')),
    ).thenAnswer((_) async => _resp(201, _uploadedJson()));

    final song = await ds.uploadSong(
      title: 'Song',
      artist: 'Artist',
      filePath: audioPath,
    );

    expect(song.id, '42');
  });

  test('uploadSong throws on non-2xx', () async {
    when(
      dio.post(any, data: anyNamed('data')),
    ).thenAnswer((_) async => _resp(500));
    expect(
      () => ds.uploadSong(title: 'S', artist: 'A', filePath: audioPath),
      throwsA(isA<Exception>()),
    );
  });

  test('uploadSong sends browser-stored (opfs:) files as bytes', () async {
    final read = <String>[];
    ds = MusicRemoteDataSourceImpl(
      dio: dio,
      readBrowserFile: (dir, name) async {
        read.add('$dir/$name');
        return [1, 2, 3];
      },
    );
    when(
      dio.post('/songs/upload', data: anyNamed('data')),
    ).thenAnswer((_) async => _resp(200, _uploadedJson()));
    await ds.uploadSong(title: 'S', artist: 'A', filePath: 'opfs:music/a.mp3');
    expect(read, ['music/a.mp3']);
    final form =
        verify(
              dio.post('/songs/upload', data: captureAnyNamed('data')),
            ).captured.single
            as FormData;
    expect(form.files.single.value.filename, 'a.mp3');
  });

  test('default browser reader is unavailable off the web', () async {
    await expectLater(
      () =>
          ds.uploadSong(title: 'S', artist: 'A', filePath: 'opfs:music/a.mp3'),
      throwsA(isA<Exception>()),
    );
  });

  test('uploadSong throws when dio throws', () async {
    when(
      dio.post(any, data: anyNamed('data')),
    ).thenThrow(Exception('network down'));
    expect(
      () => ds.uploadSong(title: 'S', artist: 'A', filePath: audioPath),
      throwsA(isA<Exception>()),
    );
  });
}
