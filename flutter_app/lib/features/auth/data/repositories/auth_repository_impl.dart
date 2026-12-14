import 'dart:convert';
import 'package:dartz/dartz.dart';
import '../../../../core/network/secure_storage.dart';
import '../../domain/entities/captcha_entity.dart';
import '../../domain/entities/user_entity.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_remote_data_source.dart';

class AuthRepositoryImpl implements AuthRepository {
  final AuthRemoteDataSource remoteDataSource;
  final SecureStorage secureStorage;

  AuthRepositoryImpl({
    required this.remoteDataSource,
    required this.secureStorage,
  });

  @override
  Future<Either<Exception, CaptchaEntity>> getCaptcha() async {
    try {
      return Right(await remoteDataSource.getCaptcha());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, bool>> getRegistrationOpen() async {
    try {
      return Right(await remoteDataSource.getRegistrationOpen());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, String>> login(
    String username,
    String password, {
    required String captchaId,
    required String captchaAnswer,
  }) async {
    try {
      final token = await remoteDataSource.login(
        username,
        password,
        captchaId: captchaId,
        captchaAnswer: captchaAnswer,
      );
      await secureStorage.saveToken(token);
      return Right(token);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, UserEntity>> register(
    String username,
    String email,
    String password,
  ) async {
    try {
      return Right(await remoteDataSource.register(username, email, password));
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, UserEntity>> getCurrentUser() async {
    try {
      return Right(await remoteDataSource.getCurrentUser());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<void> cacheUser(UserEntity user) async {
    await secureStorage.saveUser(jsonEncode(user.toJson()));
  }

  @override
  Future<UserEntity?> getCachedSession() async {
    final token = await secureStorage.getToken();
    if (token == null) return null;
    final userJson = await secureStorage.getUser();
    if (userJson == null) return null;
    return UserEntity.fromJson(jsonDecode(userJson) as Map<String, dynamic>);
  }

  @override
  Future<void> logout() async {
    await secureStorage.deleteToken();
    await secureStorage.deleteUser();
  }

  @override
  Future<Either<Exception, UserEntity>> updateProfile(
    String username, {
    String? email,
  }) async {
    try {
      return Right(
        await remoteDataSource.updateProfile(username, email: email),
      );
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, UserEntity>> uploadProfilePicture(
    List<int> bytes,
    String filename,
  ) async {
    try {
      return Right(
        await remoteDataSource.uploadProfilePicture(bytes, filename),
      );
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, void>> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    try {
      await remoteDataSource.changePassword(currentPassword, newPassword);
      return const Right(null);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, String?>> forgotPassword(String email) async {
    try {
      final token = await remoteDataSource.forgotPassword(email);
      return Right(token);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, void>> resetPassword(
    String token,
    String newPassword,
  ) async {
    try {
      await remoteDataSource.resetPassword(token, newPassword);
      return const Right(null);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, String>> createMcpToken() async {
    try {
      return Right(await remoteDataSource.createMcpToken());
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }

  @override
  Future<Either<Exception, void>> revokeMcpToken() async {
    try {
      await remoteDataSource.revokeMcpToken();
      return const Right(null);
    } catch (e) {
      return Left(Exception(e.toString()));
    }
  }
}
