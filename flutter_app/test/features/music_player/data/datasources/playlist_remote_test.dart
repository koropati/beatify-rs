import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/music_player/data/datasources/music_remote_data_source.dart';
import '../../../../mocks.mocks.dart';

Response<dynamic> _resp([dynamic data]) => Response(
  requestOptions: RequestOptions(path: '/'),
  statusCode: 200,
  data: data,
);

Map<String, dynamic> _song(int id) => {
  'id': id,
  'title': 'S$id',
  'artist': 'A',
  'duration': 60,
  'file_url': 'http://x/api/songs/stream/$id',
  'cover_image_url': 'http://x/api/image/$id.png',
};

Map<String, dynamic> _playlist() => {
  'id': 3,
  'name': 'Fav',
  'owner_id': 1,
  'songs': [_song(1)],
};

DioException _dioError(dynamic data) => DioException(
  requestOptions: RequestOptions(path: '/'),
  message: 'offline',
  response: data == null
      ? null
      : Response(
          requestOptions: RequestOptions(path: '/'),
          statusCode: 400,
          data: data,
        ),
);

void main() {
  late MockDio dio;
  late MusicRemoteDataSourceImpl ds;

  setUp(() {
    dio = MockDio();
    ds = MusicRemoteDataSourceImpl(dio: dio);
  });

  test('getPlaylists parses playlists with songs', () async {
    when(dio.get('/playlists')).thenAnswer((_) async => _resp([_playlist()]));
    final list = await ds.getPlaylists();
    expect(list.single.id, 3);
    expect(list.single.name, 'Fav');
    expect(list.single.songs.single.id, '1');
  });

  test('create / rename / add / remove hit the right endpoints', () async {
    when(
      dio.post('/playlists', data: {'name': 'Fav'}),
    ).thenAnswer((_) async => _resp(_playlist()));
    when(
      dio.put('/playlists/3', data: {'name': 'Fav'}),
    ).thenAnswer((_) async => _resp(_playlist()));
    when(
      dio.post('/playlists/3/songs/1'),
    ).thenAnswer((_) async => _resp(_playlist()));
    when(
      dio.delete('/playlists/3/songs/1'),
    ).thenAnswer((_) async => _resp(_playlist()));

    expect((await ds.createPlaylist('Fav')).id, 3);
    expect((await ds.renamePlaylist(3, 'Fav')).name, 'Fav');
    expect((await ds.addToPlaylist(3, '1')).songs, hasLength(1));
    expect((await ds.removeFromPlaylist(3, '1')).id, 3);
  });

  test('deletePlaylist calls DELETE', () async {
    when(dio.delete('/playlists/3')).thenAnswer((_) async => _resp());
    await ds.deletePlaylist(3);
    verify(dio.delete('/playlists/3')).called(1);
  });

  test('liked songs: list, like, unlike', () async {
    when(dio.get('/me/liked')).thenAnswer((_) async => _resp([_song(2)]));
    when(dio.put('/songs/2/like')).thenAnswer((_) async => _resp());
    when(dio.delete('/songs/2/like')).thenAnswer((_) async => _resp());

    expect((await ds.getLikedSongs()).single.title, 'S2');
    await ds.setLiked('2', true);
    await ds.setLiked('2', false);
    verify(dio.put('/songs/2/like')).called(1);
    verify(dio.delete('/songs/2/like')).called(1);
  });

  test('API errors surface the server detail, else the Dio message', () async {
    when(
      dio.post('/playlists/3/songs/1'),
    ).thenThrow(_dioError({'detail': 'Song already in playlist'}));
    when(dio.get('/playlists')).thenThrow(_dioError(null));

    expect(
      () => ds.addToPlaylist(3, '1'),
      throwsA(
        predicate((e) => e.toString() == 'Exception: Song already in playlist'),
      ),
    );
    expect(
      () => ds.getPlaylists(),
      throwsA(predicate((e) => e.toString() == 'Exception: offline')),
    );
  });
}
