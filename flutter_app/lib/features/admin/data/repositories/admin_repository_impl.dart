import 'package:dartz/dartz.dart';
import '../../../auth/domain/entities/user_entity.dart';
import '../../../music_player/domain/entities/song_entity.dart';
import '../../domain/entities/admin_song_page.dart';
import '../../domain/entities/ai_config_entity.dart';
import '../../domain/repositories/admin_repository.dart';
import '../datasources/admin_remote_data_source.dart';

class AdminRepositoryImpl implements AdminRepository {
  final AdminRemoteDataSource remoteDataSource;

  AdminRepositoryImpl({required this.remoteDataSource});

  @override
  Future<Either<Exception, List<UserEntity>>> getAllUsers() async {
    try {
      return Right(await remoteDataSource.getAllUsers());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, List<UserEntity>>> getUnverifiedUsers() async {
    try {
      return Right(await remoteDataSource.getUnverifiedUsers());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, UserEntity>> verifyUser(int userId) async {
    try {
      return Right(await remoteDataSource.verifyUser(userId));
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, bool>> setRegistrationOpen(bool open) async {
    try {
      return Right(await remoteDataSource.setRegistrationOpen(open));
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, UserEntity>> uploadUserPicture(
    int userId,
    List<int> bytes,
    String filename,
  ) async {
    try {
      return Right(
        await remoteDataSource.uploadUserPicture(userId, bytes, filename),
      );
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, UserEntity>> createUser({
    required String username,
    required String email,
    required String password,
    required String role,
    required bool isVerified,
  }) async {
    try {
      return Right(
        await remoteDataSource.createUser(
          username: username,
          email: email,
          password: password,
          role: role,
          isVerified: isVerified,
        ),
      );
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, UserEntity>> updateUser(
    int userId, {
    String? username,
    String? email,
    String? role,
    bool? isVerified,
  }) async {
    try {
      return Right(
        await remoteDataSource.updateUser(
          userId,
          username: username,
          email: email,
          role: role,
          isVerified: isVerified,
        ),
      );
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, AdminSongPage>> getSongs({
    int skip = 0,
    int limit = 20,
    String query = '',
  }) async {
    try {
      return Right(
        await remoteDataSource.getSongs(skip: skip, limit: limit, query: query),
      );
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, SongEntity>> updateSong(
    int songId, {
    String? title,
    String? artist,
    String? album,
    String? genre,
  }) async {
    try {
      return Right(
        await remoteDataSource.updateSong(
          songId,
          title: title,
          artist: artist,
          album: album,
          genre: genre,
        ),
      );
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, void>> deleteSong(int songId) async {
    try {
      await remoteDataSource.deleteSong(songId);
      return const Right(null);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, AiConfig>> getAiConfig() async {
    try {
      return Right(await remoteDataSource.getAiConfig());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, AiConfig>> updateAi(
    String provider, {
    String? apiKey,
    String? model,
    bool? active,
  }) async {
    try {
      return Right(
        await remoteDataSource.updateAi(
          provider,
          apiKey: apiKey,
          model: model,
          active: active,
        ),
      );
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, AiConfig>> runAiAnalysis() async {
    try {
      return Right(await remoteDataSource.runAiAnalysis());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, AiConfig>> setAiSchedule(int autoHours) async {
    try {
      return Right(await remoteDataSource.setAiSchedule(autoHours));
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, List<AiUserStatus>>> getAiUsers() async {
    try {
      return Right(await remoteDataSource.getAiUsers());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, AiUserStatus>> analyzeUser(int userId) async {
    try {
      return Right(await remoteDataSource.analyzeUser(userId));
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }
}
