import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/music_player/data/datasources/music_remote_data_source.dart';
import 'package:flutter_app/features/music_player/data/models/artist_model.dart';
import 'package:flutter_app/features/music_player/data/repositories/music_repository_impl.dart';
import 'package:flutter_app/features/music_player/domain/entities/album_entity.dart';
import 'package:flutter_app/features/music_player/domain/entities/artist_entity.dart';
import 'package:flutter_app/features/music_player/domain/entities/song_entity.dart';
import 'package:flutter_app/features/music_player/presentation/providers/music_providers.dart';
import '../../mocks.mocks.dart';

Response<dynamic> _resp(dynamic data) => Response(
  requestOptions: RequestOptions(path: '/'),
  statusCode: 200,
  data: data,
);

final _song = SongEntity(
  id: '1',
  title: 'S',
  artist: 'Nadia',
  duration: 5,
  uri: 'u',
  isLocal: false,
);
const _artist = ArtistEntity(name: 'Nadia', coverImageUrl: null, songCount: 1);

void main() {
  test('artistFromJson parses name, cover and count', () {
    final a = artistFromJson({
      'name': 'Nadia',
      'song_count': 3,
      'cover_image_url': 'http://localhost:8000/api/image/c.png',
    });
    expect(a.name, 'Nadia');
    expect(a.songCount, 3);
    expect(a.coverImageUrl, endsWith('/api/image/c.png'));
    expect(
      artistFromJson({
        'name': 'X',
        'song_count': 1,
        'cover_image_url': null,
      }).coverImageUrl,
      isNull,
    );
  });

  test('artistFromJson parses profile fields', () {
    final a = artistFromJson({
      'name': 'N',
      'song_count': 1,
      'cover_image_url': null,
      'backdrop_url': 'http://localhost:8000/api/image/b.webp',
      'description': 'Halo',
    });
    expect(a.backdropUrl, endsWith('/api/image/b.webp'));
    expect(a.description, 'Halo');
  });

  test('remote: artist info, admin update, genres', () async {
    final dio = MockDio();
    final ds = MusicRemoteDataSourceImpl(dio: dio);
    final json = {'name': 'Nadia', 'song_count': 2, 'cover_image_url': null};
    when(
      dio.get('/artists/info', queryParameters: {'name': 'Nadia'}),
    ).thenAnswer((_) async => _resp(json));
    when(
      dio.put('/admin/artists', data: anyNamed('data')),
    ).thenAnswer((_) async => _resp(json));
    when(dio.get('/genres')).thenAnswer((_) async => _resp(['Pop', 'Rock']));

    expect((await ds.getArtist('Nadia')).songCount, 2);
    expect(await ds.getGenres(), ['Pop', 'Rock']);

    await ds.updateArtist(
      'Nadia',
      description: 'Halo',
      photo: (name: 'p.png', bytes: [1]),
      backdrop: (name: 'b.png', bytes: [2]),
    );
    await ds.updateArtist('Nadia');
    final forms = verify(
      dio.put('/admin/artists', data: captureAnyNamed('data')),
    ).captured.cast<FormData>();
    expect(forms.first.fields.map((f) => '${f.key}=${f.value}'), [
      'name=Nadia',
      'description=Halo',
    ]);
    expect(forms.first.files.map((f) => f.key), ['photo', 'backdrop']);
    expect(forms.last.fields.single.key, 'name');
    expect(forms.last.files, isEmpty);
  });

  test('remote: artists page and artist songs', () async {
    final dio = MockDio();
    final ds = MusicRemoteDataSourceImpl(dio: dio);
    when(
      dio.get('/artists', queryParameters: anyNamed('queryParameters')),
    ).thenAnswer(
      (_) async => _resp([
        {'name': 'Nadia', 'song_count': 2, 'cover_image_url': null},
      ]),
    );
    when(
      dio.get('/artists/songs', queryParameters: {'name': 'Nadia'}),
    ).thenAnswer(
      (_) async => _resp([
        {
          'id': 7,
          'title': 'Ombak',
          'artist': 'Nadia',
          'duration': 9,
          'file_url': 'http://x/api/songs/stream/7',
          'cover_image_url': null,
        },
      ]),
    );

    final page = await ds.getArtistsPage(skip: 0, limit: 24, query: ' nad ');
    expect(page.single.songCount, 2);
    expect(
      verify(
        dio.get(
          '/artists',
          queryParameters: captureAnyNamed('queryParameters'),
        ),
      ).captured.single,
      {'skip': 0, 'limit': 24, 'q': 'nad'},
    );
    expect((await ds.getArtistSongs('Nadia')).single.title, 'Ombak');
  });

  test('repository wraps artist calls', () async {
    final remote = MockMusicRemoteDataSource();
    final repo = MusicRepositoryImpl(
      remoteDataSource: remote,
      localDataSource: MockMusicLocalDataSource(),
      overrideDataSource: MockLocalSongOverrideDataSource(),
    );
    when(
      remote.getArtistsPage(skip: 0, limit: 5, query: ''),
    ).thenAnswer((_) async => [_artist]);
    when(remote.getArtistSongs('Nadia')).thenThrow(Exception('x'));
    expect((await repo.getArtistsPage(skip: 0, limit: 5)).getOrElse(() => []), [
      _artist,
    ]);
    expect((await repo.getArtistSongs('Nadia')).isLeft(), isTrue);

    when(remote.getArtist('Nadia')).thenAnswer((_) async => _artist);
    when(
      remote.updateArtist('Nadia', description: 'x'),
    ).thenAnswer((_) async => _artist);
    when(remote.getGenres()).thenAnswer((_) async => ['Pop']);
    expect((await repo.getArtist('Nadia')).isRight(), isTrue);
    expect(
      (await repo.updateArtist('Nadia', description: 'x')).isRight(),
      isTrue,
    );
    expect((await repo.getGenres()).getOrElse(() => []), ['Pop']);
  });

  group('providers', () {
    late MockMusicRepositoryImpl repo;
    late ProviderContainer c;

    setUp(() {
      repo = MockMusicRepositoryImpl();
      c = ProviderContainer(
        overrides: [musicRepositoryProvider.overrideWithValue(repo)],
      );
    });
    tearDown(() => c.dispose());

    test('artistsPageProvider loads first page with query', () async {
      when(
        repo.getArtistsPage(skip: 0, limit: 24, query: 'na'),
      ).thenAnswer((_) async => const Right([_artist]));
      when(
        repo.getArtistsPage(skip: 0, limit: 24, query: ''),
      ).thenAnswer((_) async => const Right([]));
      final sub = c.listen(artistsPageProvider('na'), (_, _) {});
      c.listen(artistsPageProvider(''), (_, _) {});
      await Future<void>.delayed(Duration.zero);
      expect(sub.read().items, [_artist]);
      expect(sub.read().hasMore, isFalse);
    });

    test('artistProvider, artistNamesProvider, genresProvider', () async {
      when(
        repo.getArtist('Nadia'),
      ).thenAnswer((_) async => const Right(_artist));
      when(repo.getArtistsPage(skip: 0, limit: 200)).thenAnswer(
        (_) async => const Right([
          ArtistEntity(name: 'raka', coverImageUrl: null, songCount: 1),
          _artist,
        ]),
      );
      when(repo.getGenres()).thenAnswer((_) async => Left(Exception('x')));
      c.listen(artistProvider('Nadia'), (_, _) {});
      c.listen(artistNamesProvider, (_, _) {});
      c.listen(genresProvider, (_, _) {});
      expect(await c.read(artistProvider('Nadia').future), _artist);
      expect(await c.read(artistNamesProvider.future), ['Nadia', 'raka']);
      await expectLater(c.read(genresProvider.future), throwsException);
    });

    test('artistNamesProvider throws on failure', () async {
      when(
        repo.getArtistsPage(skip: 0, limit: 200),
      ).thenAnswer((_) async => Left(Exception('x')));
      c.listen(artistNamesProvider, (_, _) {});
      await expectLater(c.read(artistNamesProvider.future), throwsException);
    });

    test('albumNamesProvider sorts names; throws on failure', () async {
      when(repo.getAlbumsPage(skip: 0, limit: 200)).thenAnswer(
        (_) async => const Right([
          AlbumEntity(
            name: 'monokrom',
            artist: 'Tulus',
            coverImageUrl: null,
            songCount: 1,
            totalSeconds: 1,
          ),
          AlbumEntity(
            name: 'Gajah',
            artist: 'Tulus',
            coverImageUrl: null,
            songCount: 1,
            totalSeconds: 1,
          ),
        ]),
      );
      c.listen(albumNamesProvider, (_, _) {});
      expect(await c.read(albumNamesProvider.future), ['Gajah', 'monokrom']);
      when(
        repo.getAlbumsPage(skip: 0, limit: 200),
      ).thenAnswer((_) async => Left(Exception('x')));
      c.invalidate(albumNamesProvider);
      await expectLater(c.read(albumNamesProvider.future), throwsException);
    });

    test('genresProvider returns genres', () async {
      when(repo.getGenres()).thenAnswer((_) async => const Right(['Pop']));
      c.listen(genresProvider, (_, _) {});
      expect(await c.read(genresProvider.future), ['Pop']);
    });

    test(
      'ArtistActions.update refreshes artist data only on success',
      () async {
        var loads = 0;
        when(repo.getArtist('Nadia')).thenAnswer((_) async {
          loads++;
          return const Right(_artist);
        });
        when(
          repo.updateArtist('Nadia', description: 'ok'),
        ).thenAnswer((_) async => const Right(_artist));
        when(
          repo.updateArtist('Nadia', description: 'bad'),
        ).thenAnswer((_) async => Left(Exception('x')));
        c.listen(artistProvider('Nadia'), (_, _) {});
        await c.read(artistProvider('Nadia').future);
        final actions = c.read(artistActionsProvider);
        expect(
          (await actions.update('Nadia', description: 'bad')).isLeft(),
          isTrue,
        );
        await c.read(artistProvider('Nadia').future);
        expect(loads, 1);
        expect(
          (await actions.update('Nadia', description: 'ok')).isRight(),
          isTrue,
        );
        await c.read(artistProvider('Nadia').future);
        expect(loads, 2);
      },
    );

    test('artistSongsProvider returns songs or throws', () async {
      when(
        repo.getArtistSongs('Nadia'),
      ).thenAnswer((_) async => Right([_song]));
      when(
        repo.getArtistSongs('Nope'),
      ).thenAnswer((_) async => Left(Exception('x')));
      c.listen(artistSongsProvider('Nadia'), (_, _) {});
      c.listen(artistSongsProvider('Nope'), (_, _) {});
      expect(await c.read(artistSongsProvider('Nadia').future), [_song]);
      await expectLater(
        c.read(artistSongsProvider('Nope').future),
        throwsException,
      );
    });
  });
}
