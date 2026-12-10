import 'package:dio/dio.dart';
import '../../../../core/web_files/web_files.dart';
import '../../domain/entities/album_entity.dart';
import '../../domain/entities/artist_entity.dart';
import '../../domain/entities/home_feed_entity.dart';
import '../../domain/entities/playlist_entity.dart';
import '../models/album_model.dart';
import '../models/artist_model.dart';
import '../models/home_feed_model.dart';
import '../models/playlist_model.dart';
import '../models/song_model.dart';

abstract class MusicRemoteDataSource {
  Future<List<SongModel>> getOnlineSongs();
  Future<HomeFeedEntity> getHomeFeed();
  Future<List<SongModel>> getSongsPage({
    required int skip,
    required int limit,
    String query = '',
  });
  Future<List<AlbumEntity>> getAlbumsPage({
    required int skip,
    required int limit,
    String query = '',
  });
  Future<List<SongModel>> getAlbumSongs(String name);
  Future<List<ArtistEntity>> getArtistsPage({
    required int skip,
    required int limit,
    String query = '',
  });
  Future<List<SongModel>> getArtistSongs(String name);
  Future<ArtistEntity> getArtist(String name);
  Future<ArtistEntity> updateArtist(
    String name, {
    String? description,
    UploadImage? photo,
    UploadImage? backdrop,
  });
  Future<List<String>> getGenres();
  Future<void> recordPlay(String songId);
  Future<List<PlaylistEntity>> getPlaylists();
  Future<PlaylistEntity> createPlaylist(String name);
  Future<PlaylistEntity> renamePlaylist(int id, String name);
  Future<void> deletePlaylist(int id);
  Future<PlaylistEntity> addToPlaylist(int playlistId, String songId);
  Future<PlaylistEntity> removeFromPlaylist(int playlistId, String songId);
  Future<List<SongModel>> getLikedSongs();
  Future<void> setLiked(String songId, bool liked);
  Future<SongModel> uploadSong({
    required String title,
    required String artist,
    String? album,
    required String filePath,
    String? coverImagePath,
  });
}

class MusicRemoteDataSourceImpl implements MusicRemoteDataSource {
  final Dio dio;

  /// Pembaca file penyimpanan browser (bisa diganti di test).
  final Future<List<int>> Function(String dir, String name) readBrowserFile;

  MusicRemoteDataSourceImpl({
    required this.dio,
    this.readBrowserFile = readWebFile,
  });

  @override
  Future<List<SongModel>> getOnlineSongs() async {
    try {
      final response = await dio.get('/songs');
      if (response.statusCode == 200) {
        final List<dynamic> data = response.data;
        return data.map((json) => SongModel.fromJson(json)).toList();
      } else {
        throw Exception("Failed to load songs");
      }
    } catch (e) {
      throw Exception("Error fetching online songs: $e");
    }
  }

  @override
  Future<HomeFeedEntity> getHomeFeed() async {
    final response = await dio.get('/me/home');
    return homeFeedFromJson(response.data);
  }

  @override
  Future<void> recordPlay(String songId) => dio.post('/songs/$songId/play');

  /// Jalankan request; error API dilempar dengan pesan `detail` dari server.
  Future<T> _api<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on DioException catch (e) {
      final data = e.response?.data;
      throw Exception(data is Map ? data['detail'] : e.message);
    }
  }

  Future<PlaylistEntity> _playlist(Future<Response> Function() req) =>
      _api(() async => playlistFromJson((await req()).data));

  @override
  Future<List<PlaylistEntity>> getPlaylists() => _api(() async {
    final r = await dio.get('/playlists');
    return [for (final j in r.data as List) playlistFromJson(j)];
  });

  @override
  Future<PlaylistEntity> createPlaylist(String name) =>
      _playlist(() => dio.post('/playlists', data: {'name': name}));

  @override
  Future<PlaylistEntity> renamePlaylist(int id, String name) =>
      _playlist(() => dio.put('/playlists/$id', data: {'name': name}));

  @override
  Future<void> deletePlaylist(int id) =>
      _api(() => dio.delete('/playlists/$id'));

  @override
  Future<PlaylistEntity> addToPlaylist(int playlistId, String songId) =>
      _playlist(() => dio.post('/playlists/$playlistId/songs/$songId'));

  @override
  Future<PlaylistEntity> removeFromPlaylist(int playlistId, String songId) =>
      _playlist(() => dio.delete('/playlists/$playlistId/songs/$songId'));

  @override
  Future<List<SongModel>> getLikedSongs() => _api(() async {
    final r = await dio.get('/me/liked');
    return [for (final j in r.data as List) SongModel.fromJson(j)];
  });

  @override
  Future<void> setLiked(String songId, bool liked) => _api(
    () => liked
        ? dio.put('/songs/$songId/like')
        : dio.delete('/songs/$songId/like'),
  );

  Map<String, dynamic> _page(int skip, int limit, String query) => {
    'skip': skip,
    'limit': limit,
    if (query.trim().isNotEmpty) 'q': query.trim(),
  };

  @override
  Future<List<SongModel>> getSongsPage({
    required int skip,
    required int limit,
    String query = '',
  }) async {
    final r = await dio.get(
      '/songs',
      queryParameters: _page(skip, limit, query),
    );
    return [for (final j in r.data as List) SongModel.fromJson(j)];
  }

  @override
  Future<List<AlbumEntity>> getAlbumsPage({
    required int skip,
    required int limit,
    String query = '',
  }) async {
    final r = await dio.get(
      '/albums',
      queryParameters: _page(skip, limit, query),
    );
    return [for (final j in r.data as List) albumFromJson(j)];
  }

  @override
  Future<List<SongModel>> getAlbumSongs(String name) async {
    final r = await dio.get('/albums/songs', queryParameters: {'name': name});
    return [for (final j in r.data as List) SongModel.fromJson(j)];
  }

  @override
  Future<List<ArtistEntity>> getArtistsPage({
    required int skip,
    required int limit,
    String query = '',
  }) async {
    final r = await dio.get(
      '/artists',
      queryParameters: _page(skip, limit, query),
    );
    return [for (final j in r.data as List) artistFromJson(j)];
  }

  @override
  Future<List<SongModel>> getArtistSongs(String name) async {
    final r = await dio.get('/artists/songs', queryParameters: {'name': name});
    return [for (final j in r.data as List) SongModel.fromJson(j)];
  }

  @override
  Future<ArtistEntity> getArtist(String name) => _api(() async {
    final r = await dio.get('/artists/info', queryParameters: {'name': name});
    return artistFromJson(r.data);
  });

  @override
  Future<ArtistEntity> updateArtist(
    String name, {
    String? description,
    UploadImage? photo,
    UploadImage? backdrop,
  }) => _api(() async {
    MultipartFile file(UploadImage f) =>
        MultipartFile.fromBytes(f.bytes, filename: f.name);
    final form = FormData.fromMap({
      'name': name,
      'description': ?description,
      if (photo != null) 'photo': file(photo),
      if (backdrop != null) 'backdrop': file(backdrop),
    });
    final r = await dio.put('/admin/artists', data: form);
    return artistFromJson(r.data);
  });

  @override
  Future<List<String>> getGenres() => _api(() async {
    final r = await dio.get('/genres');
    return [for (final g in r.data as List) g as String];
  });

  /// File perangkat (HP) atau salinan di penyimpanan browser (web, `opfs:`).
  Future<MultipartFile> _file(String path) async {
    if (!isOpfsPath(path)) return MultipartFile.fromFile(path);
    final (dir, name) = splitOpfsPath(path);
    return MultipartFile.fromBytes(
      await readBrowserFile(dir, name),
      filename: name,
    );
  }

  @override
  Future<SongModel> uploadSong({
    required String title,
    required String artist,
    String? album,
    required String filePath,
    String? coverImagePath,
  }) async {
    try {
      final formData = FormData.fromMap({
        'title': title,
        'artist': artist,
        if (album != null && album.isNotEmpty) 'album': album,
        'audio_file': await _file(filePath),
      });
      if (coverImagePath != null) {
        formData.files.add(
          MapEntry('cover_image', await MultipartFile.fromFile(coverImagePath)),
        );
      }

      final response = await dio.post('/songs/upload', data: formData);
      final code = response.statusCode ?? 0;
      if (code >= 200 && code < 300) {
        return SongModel.fromJson(response.data);
      }
      throw Exception("Failed to upload song");
    } catch (e) {
      throw Exception("Error uploading song: $e");
    }
  }
}
