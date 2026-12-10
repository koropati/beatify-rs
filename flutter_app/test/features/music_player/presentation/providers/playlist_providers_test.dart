import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_app/features/music_player/domain/entities/playlist_entity.dart';
import 'package:flutter_app/features/music_player/domain/entities/song_entity.dart';
import 'package:flutter_app/features/music_player/presentation/providers/music_providers.dart';
import 'package:flutter_app/features/music_player/presentation/providers/playlist_providers.dart';
import '../../../../mocks.mocks.dart';

SongEntity _song(String id) => SongEntity(
  id: id,
  title: id,
  artist: 'A',
  duration: 10,
  uri: 'u',
  isLocal: false,
);

void main() {
  late MockMusicRepositoryImpl repo;
  const p1 = PlaylistEntity(id: 1, name: 'One');

  setUp(() {
    repo = MockMusicRepositoryImpl();
    when(repo.getLikedSongs()).thenAnswer((_) async => Right([_song('a')]));
  });

  ProviderContainer container() => ProviderContainer(
    overrides: [
      musicRepositoryProvider.overrideWithValue(repo),
      currentUserIdProvider.overrideWithValue(1),
    ],
  );

  test('errorMessage strips Exception prefixes', () {
    expect(errorMessage(Exception('Exception: boom')), 'boom');
  });

  group('playlists', () {
    test('playlistsProvider and playlistByIdProvider', () async {
      when(repo.getPlaylists()).thenAnswer((_) async => const Right([p1]));
      final c = container();
      expect(await c.read(playlistsProvider.future), [p1]);
      expect(c.read(playlistByIdProvider(1)).value, p1);
      expect(c.read(playlistByIdProvider(2)).value, isNull);
    });

    test('playlistsProvider throws on failure', () async {
      when(
        repo.getPlaylists(),
      ).thenAnswer((_) async => Left(Exception('down')));
      final c = container();
      await expectLater(c.read(playlistsProvider.future), throwsException);
    });

    test('actions trim names and reload playlists only on success', () async {
      var loads = 0;
      when(repo.getPlaylists()).thenAnswer((_) async {
        loads++;
        return const Right([p1]);
      });
      when(repo.createPlaylist('New')).thenAnswer((_) async => const Right(p1));
      when(
        repo.renamePlaylist(1, 'R'),
      ).thenAnswer((_) async => const Right(p1));
      when(repo.deletePlaylist(1)).thenAnswer((_) async => const Right(null));
      when(repo.addToPlaylist(1, 's')).thenAnswer((_) async => const Right(p1));
      when(
        repo.removeFromPlaylist(1, 's'),
      ).thenAnswer((_) async => Left(Exception('x')));

      final c = container();
      final sub = c.listen(playlistsProvider, (_, _) {});
      await c.read(playlistsProvider.future);
      final a = c.read(playlistActionsProvider);

      expect((await a.create(' New ')).isRight(), isTrue);
      await c.read(playlistsProvider.future);
      expect(loads, 2);
      await a.rename(1, 'R ');
      await a.delete(1);
      await a.addSong(1, 's');
      await c.read(playlistsProvider.future);
      expect(loads, 3); // invalidasi beruntun digabung jadi satu muat ulang
      expect((await a.removeSong(1, 's')).isLeft(), isTrue);
      await c.read(playlistsProvider.future);
      expect(loads, 3);
      sub.close();
    });
  });

  group('liked songs', () {
    test('loads, exposes ids, and toggles optimistically', () async {
      when(repo.setLiked(any, any)).thenAnswer((_) async => const Right(null));
      final c = container();
      final n = c.read(likedSongsProvider.notifier);
      await n.load();
      expect(c.read(likedIdsProvider), {'a'});

      final like = n.toggle(_song('b'));
      expect(c.read(likedIdsProvider), {'a', 'b'}); // langsung, sebelum server
      expect((await like).getOrElse(() => false), isTrue);
      expect(
        c.read(likedSongsProvider).value!.first.id,
        'b',
      ); // terbaru di atas
      verify(repo.setLiked('b', true)).called(1);

      expect((await n.toggle(_song('a'))).getOrElse(() => true), isFalse);
      expect(c.read(likedIdsProvider), {'b'});
      verify(repo.setLiked('a', false)).called(1);
    });

    test('reverts when the server fails', () async {
      when(
        repo.setLiked('b', true),
      ).thenAnswer((_) async => Left(Exception('x')));
      final c = container();
      final n = c.read(likedSongsProvider.notifier);
      await n.load();
      expect((await n.toggle(_song('b'))).isLeft(), isTrue);
      expect(c.read(likedIdsProvider), {'a'});
    });

    test('load error becomes AsyncError; empty ids while loading', () async {
      when(repo.getLikedSongs()).thenAnswer((_) async => Left(Exception('x')));
      final c = container();
      expect(c.read(likedIdsProvider), isEmpty);
      await c.read(likedSongsProvider.notifier).load();
      expect(c.read(likedSongsProvider).hasError, isTrue);
    });

    test('load after dispose is ignored', () async {
      final c = container();
      final n = c.read(likedSongsProvider.notifier);
      c.dispose();
      await n.load();
      expect(n.mounted, isFalse);
    });
  });
}
