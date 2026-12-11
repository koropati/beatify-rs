import 'package:dio/dio.dart';
import '../../../auth/data/datasources/auth_remote_data_source.dart'
    show imageType;
import '../../../auth/domain/entities/user_entity.dart';
import '../../../music_player/domain/entities/song_entity.dart';
import '../../../music_player/data/models/song_model.dart';
import '../../domain/entities/admin_song_page.dart';
import '../../domain/entities/ai_config_entity.dart';

abstract class AdminRemoteDataSource {
  Future<List<UserEntity>> getAllUsers();
  Future<List<UserEntity>> getUnverifiedUsers();
  Future<UserEntity> verifyUser(int userId);
  Future<bool> setRegistrationOpen(bool open);
  Future<UserEntity> uploadUserPicture(
    int userId,
    List<int> bytes,
    String filename,
  );
  Future<UserEntity> createUser({
    required String username,
    required String email,
    required String password,
    required String role,
    required bool isVerified,
  });
  Future<UserEntity> updateUser(
    int userId, {
    String? username,
    String? email,
    String? role,
    bool? isVerified,
  });

  /// Lagu publik terbaru dulu, ber-halaman; [query] mencari judul/artis/album/genre.
  Future<AdminSongPage> getSongs({
    int skip = 0,
    int limit = 20,
    String query = '',
  });
  Future<SongEntity> updateSong(
    int songId, {
    String? title,
    String? artist,
    String? album,
    String? genre,
  });
  Future<void> deleteSong(int songId);
  Future<AiConfig> getAiConfig();

  /// [apiKey]/[model] kosong = hapus/kembali ke default; null = tidak diubah.
  Future<AiConfig> updateAi(
    String provider, {
    String? apiKey,
    String? model,
    bool? active,
  });

  /// Mulai analisis di server (berjalan di latar belakang).
  Future<AiConfig> runAiAnalysis();

  /// Interval analisis personal otomatis (jam); 0 = mati.
  Future<AiConfig> setAiSchedule(int autoHours);
  Future<List<AiUserStatus>> getAiUsers();

  /// Mulai analisis personal seorang user (berjalan di latar belakang).
  Future<AiUserStatus> analyzeUser(int userId);
}

class AdminRemoteDataSourceImpl implements AdminRemoteDataSource {
  final Dio dio;

  AdminRemoteDataSourceImpl({required this.dio});

  List<UserEntity> _parseUsers(dynamic data) =>
      (data as List).map((e) => UserEntity.fromJson(e)).toList();

  @override
  Future<List<UserEntity>> getAllUsers() async {
    try {
      final response = await dio.get('/admin/users');
      if (response.statusCode == 200) return _parseUsers(response.data);
      throw Exception("Failed to load users");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error loading users");
    }
  }

  @override
  Future<List<UserEntity>> getUnverifiedUsers() async {
    try {
      final response = await dio.get('/admin/users/unverified');
      if (response.statusCode == 200) return _parseUsers(response.data);
      throw Exception("Failed to load users");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error loading users");
    }
  }

  @override
  Future<UserEntity> verifyUser(int userId) async {
    try {
      final response = await dio.put('/admin/users/$userId/verify');
      if (response.statusCode == 200) return UserEntity.fromJson(response.data);
      throw Exception("Failed to verify user");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error verifying user");
    }
  }

  @override
  Future<bool> setRegistrationOpen(bool open) async {
    try {
      final response = await dio.put(
        '/admin/settings',
        data: {'registration_open': open},
      );
      return response.data['registration_open'] == true;
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error saving settings");
    }
  }

  @override
  Future<UserEntity> uploadUserPicture(
    int userId,
    List<int> bytes,
    String filename,
  ) async {
    try {
      final response = await dio.post(
        '/admin/users/$userId/picture',
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(
            bytes,
            filename: filename,
            contentType: imageType(filename),
          ),
        }),
      );
      return UserEntity.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error uploading picture");
    }
  }

  @override
  Future<UserEntity> createUser({
    required String username,
    required String email,
    required String password,
    required String role,
    required bool isVerified,
  }) async {
    try {
      final response = await dio.post(
        '/admin/users',
        data: {
          'username': username,
          'email': email,
          'password': password,
          'role': role,
          'is_verified': isVerified,
        },
      );
      if (response.statusCode == 200) return UserEntity.fromJson(response.data);
      throw Exception("Failed to create user");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error creating user");
    }
  }

  @override
  Future<UserEntity> updateUser(
    int userId, {
    String? username,
    String? email,
    String? role,
    bool? isVerified,
  }) async {
    try {
      final response = await dio.put(
        '/admin/users/$userId',
        data: {
          'username': ?username,
          if (email != null && email.isNotEmpty) 'email': email,
          'role': ?role,
          'is_verified': ?isVerified,
        },
      );
      if (response.statusCode == 200) return UserEntity.fromJson(response.data);
      throw Exception("Failed to update user");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error updating user");
    }
  }

  @override
  Future<AdminSongPage> getSongs({
    int skip = 0,
    int limit = 20,
    String query = '',
  }) async {
    try {
      final response = await dio.get(
        '/admin/songs',
        queryParameters: {
          'skip': skip,
          'limit': limit,
          if (query.isNotEmpty) 'q': query,
        },
      );
      if (response.statusCode == 200) {
        final songs = [
          for (final e in response.data as List) SongModel.fromJson(e),
        ];
        final total = int.tryParse(
          response.headers.value('x-total-count') ?? '',
        );
        return AdminSongPage(songs: songs, total: total ?? skip + songs.length);
      }
      throw Exception("Failed to load songs");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error loading songs");
    }
  }

  @override
  Future<SongEntity> updateSong(
    int songId, {
    String? title,
    String? artist,
    String? album,
    String? genre,
  }) async {
    try {
      final response = await dio.put(
        '/admin/songs/$songId',
        data: {
          'title': ?title,
          'artist': ?artist,
          'album': ?album,
          'genre': ?genre,
        },
      );
      if (response.statusCode == 200) return SongModel.fromJson(response.data);
      throw Exception("Failed to update song");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error updating song");
    }
  }

  @override
  Future<void> deleteSong(int songId) async {
    try {
      final response = await dio.delete('/admin/songs/$songId');
      final code = response.statusCode ?? 0;
      if (code >= 200 && code < 300) return;
      throw Exception("Failed to delete song");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error deleting song");
    }
  }

  @override
  Future<AiConfig> getAiConfig() async {
    try {
      final response = await dio.get('/admin/ai');
      return AiConfig.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['detail'] ?? "Error loading AI settings",
      );
    }
  }

  @override
  Future<AiConfig> updateAi(
    String provider, {
    String? apiKey,
    String? model,
    bool? active,
  }) async {
    try {
      final response = await dio.put(
        '/admin/ai',
        data: {
          'provider': provider,
          'api_key': ?apiKey,
          'model': ?model,
          'active': ?active,
        },
      );
      return AiConfig.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error saving AI settings");
    }
  }

  @override
  Future<AiConfig> runAiAnalysis() async {
    try {
      final response = await dio.post('/admin/ai/analyze');
      return AiConfig.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error starting analysis");
    }
  }

  @override
  Future<AiConfig> setAiSchedule(int autoHours) async {
    try {
      final response = await dio.put(
        '/admin/ai/schedule',
        data: {'auto_hours': autoHours},
      );
      return AiConfig.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error saving schedule");
    }
  }

  @override
  Future<List<AiUserStatus>> getAiUsers() async {
    try {
      final response = await dio.get('/admin/ai/users');
      return [for (final u in response.data as List) AiUserStatus.fromJson(u)];
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error loading users");
    }
  }

  @override
  Future<AiUserStatus> analyzeUser(int userId) async {
    try {
      final response = await dio.post('/admin/ai/users/$userId/analyze');
      return AiUserStatus.fromJson(response.data);
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error starting analysis");
    }
  }
}
