import 'package:dartz/dartz.dart';
import '../entities/album_entity.dart';
import '../entities/artist_entity.dart';
import '../entities/home_feed_entity.dart';
import '../entities/playlist_entity.dart';
import '../entities/song_entity.dart';
import '../entities/local_song_override_entity.dart';

abstract class MusicRepository {
  Future<Either<Exception, List<SongEntity>>> getOnlineSongs();
  Future<Either<Exception, HomeFeedEntity>> getHomeFeed();
  Future<Either<Exception, void>> recordPlay(String songId);
  Future<Either<Exception, List<PlaylistEntity>>> getPlaylists();
  Future<Either<Exception, PlaylistEntity>> createPlaylist(String name);
  Future<Either<Exception, PlaylistEntity>> renamePlaylist(int id, String name);
  Future<Either<Exception, void>> deletePlaylist(int id);
  Future<Either<Exception, PlaylistEntity>> addToPlaylist(
    int playlistId,
    String songId,
  );
  Future<Either<Exception, PlaylistEntity>> removeFromPlaylist(
    int playlistId,
    String songId,
  );
  Future<Either<Exception, List<SongEntity>>> getLikedSongs();
  Future<Either<Exception, void>> setLiked(String songId, bool liked);
  Future<Either<Exception, List<SongEntity>>> getSongsPage({
    required int skip,
    required int limit,
    String query = '',
  });
  Future<Either<Exception, List<AlbumEntity>>> getAlbumsPage({
    required int skip,
    required int limit,
    String query = '',
  });
  Future<Either<Exception, List<SongEntity>>> getAlbumSongs(String name);
  Future<Either<Exception, List<ArtistEntity>>> getArtistsPage({
    required int skip,
    required int limit,
    String query = '',
  });
  Future<Either<Exception, List<SongEntity>>> getArtistSongs(String name);
  Future<Either<Exception, ArtistEntity>> getArtist(String name);
  Future<Either<Exception, ArtistEntity>> updateArtist(
    String name, {
    String? description,
    UploadImage? photo,
    UploadImage? backdrop,
  });
  Future<Either<Exception, List<String>>> getGenres();
  Future<Either<Exception, List<SongEntity>>> getLocalSongs();
  Future<Either<Exception, void>> updateLocalSongMetadata(
    String songId, {
    String? title,
    String? artist,
    String? album,
    String? coverImagePath,
  });
  Future<Either<Exception, SongEntity>> uploadLocalSongToPublic(
    SongEntity song, {
    String? coverImagePath,
  });
  Future<Either<Exception, List<LocalSongOverrideEntity>>>
  getLocalSongOverrides();
}
