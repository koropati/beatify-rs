import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/music_player/data/models/song_model.dart';
import 'package:flutter_app/features/music_player/data/repositories/music_repository_impl.dart';
import 'package:flutter_app/features/music_player/domain/entities/playlist_entity.dart';
import '../../../../mocks.mocks.dart';

void main() {
  late MockMusicRemoteDataSource remote;
  late MusicRepositoryImpl repo;
  const playlist = PlaylistEntity(id: 1, name: 'P');
  final song = SongModel(
    id: '5',
    title: 'S',
    artist: 'A',
    duration: 10,
    uri: 'u',
    isLocal: false,
  );

  setUp(() {
    remote = MockMusicRemoteDataSource();
    repo = MusicRepositoryImpl(
      remoteDataSource: remote,
      localDataSource: MockMusicLocalDataSource(),
      overrideDataSource: MockLocalSongOverrideDataSource(),
    );
  });

  test('success paths wrap results in Right', () async {
    when(remote.getPlaylists()).thenAnswer((_) async => [playlist]);
    when(remote.createPlaylist('P')).thenAnswer((_) async => playlist);
    when(remote.renamePlaylist(1, 'P')).thenAnswer((_) async => playlist);
    when(remote.deletePlaylist(1)).thenAnswer((_) async {});
    when(remote.addToPlaylist(1, '5')).thenAnswer((_) async => playlist);
    when(remote.removeFromPlaylist(1, '5')).thenAnswer((_) async => playlist);
    when(remote.getLikedSongs()).thenAnswer((_) async => [song]);
    when(remote.setLiked('5', true)).thenAnswer((_) async {});

    expect((await repo.getPlaylists()).getOrElse(() => []), [playlist]);
    expect((await repo.createPlaylist('P')).isRight(), isTrue);
    expect((await repo.renamePlaylist(1, 'P')).isRight(), isTrue);
    expect((await repo.deletePlaylist(1)).isRight(), isTrue);
    expect((await repo.addToPlaylist(1, '5')).isRight(), isTrue);
    expect((await repo.removeFromPlaylist(1, '5')).isRight(), isTrue);
    expect((await repo.getLikedSongs()).getOrElse(() => []), [song]);
    expect((await repo.setLiked('5', true)).isRight(), isTrue);
  });

  test('failures become Left', () async {
    when(remote.getPlaylists()).thenThrow(Exception('x'));
    when(remote.setLiked('5', false)).thenThrow(Exception('x'));
    expect((await repo.getPlaylists()).isLeft(), isTrue);
    expect((await repo.setLiked('5', false)).isLeft(), isTrue);
  });
}
