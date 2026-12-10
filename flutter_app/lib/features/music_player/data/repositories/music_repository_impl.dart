import 'package:dartz/dartz.dart';
import '../../domain/entities/album_entity.dart';
import '../../domain/entities/artist_entity.dart';
import '../../domain/entities/home_feed_entity.dart';
import '../../domain/entities/playlist_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../../domain/entities/local_song_override_entity.dart';
import '../../domain/repositories/music_repository.dart';
import '../datasources/local_song_override_data_source.dart';
import '../datasources/music_local_data_source.dart';
import '../datasources/music_remote_data_source.dart';

class MusicRepositoryImpl implements MusicRepository {
  final MusicRemoteDataSource remoteDataSource;
  final MusicLocalDataSource localDataSource;
  final LocalSongOverrideDataSource overrideDataSource;

  MusicRepositoryImpl({
    required this.remoteDataSource,
    required this.localDataSource,
    required this.overrideDataSource,
  });

  @override
  Future<Either<Exception, List<SongEntity>>> getOnlineSongs() async {
    try {
      final remoteSongs = await remoteDataSource.getOnlineSongs();
      return Right(remoteSongs);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, HomeFeedEntity>> getHomeFeed() async {
    try {
      return Right(await remoteDataSource.getHomeFeed());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, void>> recordPlay(String songId) async {
    try {
      return Right(await remoteDataSource.recordPlay(songId));
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  Future<Either<Exception, T>> _guard<T>(Future<T> Function() f) async {
    try {
      return Right(await f());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, List<PlaylistEntity>>> getPlaylists() =>
      _guard(remoteDataSource.getPlaylists);

  @override
  Future<Either<Exception, PlaylistEntity>> createPlaylist(String name) =>
      _guard(() => remoteDataSource.createPlaylist(name));

  @override
  Future<Either<Exception, PlaylistEntity>> renamePlaylist(
    int id,
    String name,
  ) => _guard(() => remoteDataSource.renamePlaylist(id, name));

  @override
  Future<Either<Exception, void>> deletePlaylist(int id) =>
      _guard(() => remoteDataSource.deletePlaylist(id));

  @override
  Future<Either<Exception, PlaylistEntity>> addToPlaylist(
    int playlistId,
    String songId,
  ) => _guard(() => remoteDataSource.addToPlaylist(playlistId, songId));

  @override
  Future<Either<Exception, PlaylistEntity>> removeFromPlaylist(
    int playlistId,
    String songId,
  ) => _guard(() => remoteDataSource.removeFromPlaylist(playlistId, songId));

  @override
  Future<Either<Exception, List<SongEntity>>> getLikedSongs() =>
      _guard(remoteDataSource.getLikedSongs);

  @override
  Future<Either<Exception, void>> setLiked(String songId, bool liked) =>
      _guard(() => remoteDataSource.setLiked(songId, liked));

  @override
  Future<Either<Exception, List<SongEntity>>> getSongsPage({
    required int skip,
    required int limit,
    String query = '',
  }) => _guard(
    () => remoteDataSource.getSongsPage(skip: skip, limit: limit, query: query),
  );

  @override
  Future<Either<Exception, List<AlbumEntity>>> getAlbumsPage({
    required int skip,
    required int limit,
    String query = '',
  }) => _guard(
    () =>
        remoteDataSource.getAlbumsPage(skip: skip, limit: limit, query: query),
  );

  @override
  Future<Either<Exception, List<SongEntity>>> getAlbumSongs(String name) =>
      _guard(() => remoteDataSource.getAlbumSongs(name));

  @override
  Future<Either<Exception, List<ArtistEntity>>> getArtistsPage({
    required int skip,
    required int limit,
    String query = '',
  }) => _guard(
    () =>
        remoteDataSource.getArtistsPage(skip: skip, limit: limit, query: query),
  );

  @override
  Future<Either<Exception, List<SongEntity>>> getArtistSongs(String name) =>
      _guard(() => remoteDataSource.getArtistSongs(name));

  @override
  Future<Either<Exception, ArtistEntity>> getArtist(String name) =>
      _guard(() => remoteDataSource.getArtist(name));

  @override
  Future<Either<Exception, ArtistEntity>> updateArtist(
    String name, {
    String? description,
    UploadImage? photo,
    UploadImage? backdrop,
  }) => _guard(
    () => remoteDataSource.updateArtist(
      name,
      description: description,
      photo: photo,
      backdrop: backdrop,
    ),
  );

  @override
  Future<Either<Exception, List<String>>> getGenres() =>
      _guard(remoteDataSource.getGenres);

  @override
  Future<Either<Exception, List<SongEntity>>> getLocalSongs() async {
    try {
      final rawSongs = await localDataSource.getLocalSongs();
      final overrides = await overrideDataSource.getAll();
      final byId = {for (final o in overrides) o.songId: o};

      final merged = rawSongs.map((song) {
        final o = byId[song.id];
        if (o == null) return song;
        return SongEntity(
          id: song.id,
          title: o.title ?? song.title,
          artist: o.artist ?? song.artist,
          album: o.album ?? song.album,
          duration: song.duration,
          uri: song.uri,
          coverImageUrl: song.coverImageUrl,
          coverImagePath: o.coverImagePath ?? song.coverImagePath,
          isLocal: true,
        );
      }).toList();

      return Right(merged);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, void>> updateLocalSongMetadata(
    String songId, {
    String? title,
    String? artist,
    String? album,
    String? coverImagePath,
  }) async {
    try {
      await overrideDataSource.upsert(
        songId,
        title: title,
        artist: artist,
        album: album,
        coverImagePath: coverImagePath,
      );
      return const Right(null);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, SongEntity>> uploadLocalSongToPublic(
    SongEntity song, {
    String? coverImagePath,
  }) async {
    try {
      final uploaded = await remoteDataSource.uploadSong(
        title: song.title,
        artist: song.artist,
        album: song.album,
        filePath: song.uri,
        coverImagePath: coverImagePath ?? song.coverImagePath,
      );
      final backendId = int.tryParse(uploaded.id);
      if (backendId != null) {
        await overrideDataSource.setBackendSongId(song.id, backendId);
      }
      return Right(uploaded);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, List<LocalSongOverrideEntity>>>
  getLocalSongOverrides() async {
    try {
      final overrides = await overrideDataSource.getAll();
      return Right(overrides);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }
}
