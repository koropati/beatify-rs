import 'package:dartz/dartz.dart';
import '../../../auth/domain/entities/user_entity.dart';
import '../../../music_player/domain/entities/song_entity.dart';
import '../entities/admin_song_page.dart';
import '../entities/ai_config_entity.dart';

abstract class AdminRepository {
  Future<Either<Exception, List<UserEntity>>> getAllUsers();
  Future<Either<Exception, List<UserEntity>>> getUnverifiedUsers();
  Future<Either<Exception, UserEntity>> verifyUser(int userId);
  Future<Either<Exception, bool>> setRegistrationOpen(bool open);
  Future<Either<Exception, UserEntity>> uploadUserPicture(
    int userId,
    List<int> bytes,
    String filename,
  );
  Future<Either<Exception, UserEntity>> createUser({
    required String username,
    required String email,
    required String password,
    required String role,
    required bool isVerified,
  });
  Future<Either<Exception, UserEntity>> updateUser(
    int userId, {
    String? username,
    String? email,
    String? role,
    bool? isVerified,
  });
  Future<Either<Exception, AdminSongPage>> getSongs({
    int skip = 0,
    int limit = 20,
    String query = '',
  });
  Future<Either<Exception, SongEntity>> updateSong(
    int songId, {
    String? title,
    String? artist,
    String? album,
    String? genre,
  });
  Future<Either<Exception, void>> deleteSong(int songId);
  Future<Either<Exception, AiConfig>> getAiConfig();
  Future<Either<Exception, AiConfig>> updateAi(
    String provider, {
    String? apiKey,
    String? model,
    bool? active,
  });
  Future<Either<Exception, AiConfig>> runAiAnalysis();
  Future<Either<Exception, AiConfig>> setAiSchedule(int autoHours);
  Future<Either<Exception, List<AiUserStatus>>> getAiUsers();
  Future<Either<Exception, AiUserStatus>> analyzeUser(int userId);
}
