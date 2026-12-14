import 'package:dio/dio.dart';
import '../../domain/entities/captcha_entity.dart';
import '../../domain/entities/user_entity.dart';

abstract class AuthRemoteDataSource {
  Future<CaptchaEntity> getCaptcha();
  Future<bool> getRegistrationOpen();
  Future<String> login(
    String username,
    String password, {
    required String captchaId,
    required String captchaAnswer,
  });
  Future<UserEntity> register(String username, String email, String password);
  Future<UserEntity> getCurrentUser();
  Future<UserEntity> updateProfile(String username, {String? email});
  Future<UserEntity> uploadProfilePicture(List<int> bytes, String filename);
  Future<void> changePassword(String currentPassword, String newPassword);
  Future<String?> forgotPassword(String email);
  Future<void> resetPassword(String token, String newPassword);
  Future<String> createMcpToken();
  Future<void> revokeMcpToken();
}

class AuthRemoteDataSourceImpl implements AuthRemoteDataSource {
  final Dio dio;

  AuthRemoteDataSourceImpl({required this.dio});

  @override
  Future<CaptchaEntity> getCaptcha() async {
    final response = await dio.get('/auth/captcha');
    return CaptchaEntity.fromJson(response.data);
  }

  @override
  Future<bool> getRegistrationOpen() async {
    final response = await dio.get('/settings');
    return response.data['registration_open'] == true;
  }

  @override
  Future<String> login(
    String username,
    String password, {
    required String captchaId,
    required String captchaAnswer,
  }) async {
    try {
      final response = await dio.post(
        '/auth/login',
        data: FormData.fromMap({
          'username': username,
          'password': password,
          'captcha_id': captchaId,
          'captcha_answer': captchaAnswer,
        }),
      );
      if (response.statusCode == 200) return response.data['access_token'];
      throw Exception("Login failed");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error logging in");
    }
  }

  @override
  Future<UserEntity> register(
    String username,
    String email,
    String password,
  ) async {
    try {
      final response = await dio.post(
        '/auth/register',
        data: {'username': username, 'email': email, 'password': password},
      );
      if (response.statusCode == 200) return UserEntity.fromJson(response.data);
      throw Exception("Registration failed");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error registering");
    }
  }

  @override
  Future<UserEntity> getCurrentUser() async {
    try {
      final response = await dio.get('/users/me');
      if (response.statusCode == 200) return UserEntity.fromJson(response.data);
      throw Exception("Failed to get current user");
    } catch (e) {
      throw Exception("Error getting current user: $e");
    }
  }

  @override
  Future<UserEntity> updateProfile(String username, {String? email}) async {
    try {
      final response = await dio.put(
        '/users/me',
        data: {
          'username': username,
          if (email != null && email.isNotEmpty) 'email': email,
        },
      );
      if (response.statusCode == 200) return UserEntity.fromJson(response.data);
      throw Exception("Failed to update profile");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error updating profile");
    }
  }

  @override
  Future<UserEntity> uploadProfilePicture(
    List<int> bytes,
    String filename,
  ) async {
    try {
      // Pakai bytes (bukan path) supaya jalan juga di web, yang tidak punya path file.
      final formData = FormData.fromMap({
        'file': MultipartFile.fromBytes(
          bytes,
          filename: filename,
          contentType: imageType(filename),
        ),
      });
      final response = await dio.post('/users/me/picture', data: formData);
      final code = response.statusCode ?? 0;
      if (code >= 200 && code < 300) return UserEntity.fromJson(response.data);
      throw Exception("Failed to upload profile picture");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error uploading picture");
    }
  }

  @override
  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    try {
      final response = await dio.put(
        '/users/me/password',
        data: {
          'current_password': currentPassword,
          'new_password': newPassword,
        },
      );
      if (response.statusCode != 200)
        throw Exception("Failed to change password");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error changing password");
    }
  }

  @override
  Future<String?> forgotPassword(String email) async {
    try {
      final response = await dio.post(
        '/auth/forgot-password',
        data: {'email': email},
      );
      if (response.statusCode == 200) return response.data['token'] as String?;
      throw Exception("Failed to request password reset");
    } on DioException catch (e) {
      throw Exception(
        e.response?.data['detail'] ?? "Error requesting password reset",
      );
    }
  }

  @override
  Future<void> resetPassword(String token, String newPassword) async {
    try {
      final response = await dio.post(
        '/auth/reset-password',
        data: {'token': token, 'new_password': newPassword},
      );
      if (response.statusCode != 200)
        throw Exception("Failed to reset password");
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error resetting password");
    }
  }

  /// Token pribadi untuk klien MCP; token lama otomatis tidak berlaku.
  @override
  Future<String> createMcpToken() async {
    try {
      final response = await dio.post('/users/me/mcp-token');
      return response.data['token'] as String;
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error creating MCP token");
    }
  }

  @override
  Future<void> revokeMcpToken() async {
    try {
      await dio.delete('/users/me/mcp-token');
    } on DioException catch (e) {
      throw Exception(e.response?.data['detail'] ?? "Error revoking MCP token");
    }
  }
}

/// Backend menolak file tanpa Content-Type image/*; fromBytes default-nya octet-stream.
/// Content-Type gambar dari nama file (server menolak upload tanpa `image/*`).
DioMediaType imageType(String filename) {
  final ext = filename.split('.').last.toLowerCase();
  return DioMediaType('image', ext == 'jpg' ? 'jpeg' : ext);
}
