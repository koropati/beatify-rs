import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/network/secure_storage.dart';
import '../../domain/entities/user_entity.dart';
import '../../data/datasources/auth_remote_data_source.dart';
import '../../data/repositories/auth_repository_impl.dart';
import '../../../music_player/presentation/providers/music_providers.dart';
import '../../domain/entities/captcha_entity.dart';

final secureStorageProvider = Provider<SecureStorage>((ref) => SecureStorage());

final authRemoteDataSourceProvider = Provider<AuthRemoteDataSource>((ref) {
  return AuthRemoteDataSourceImpl(dio: ref.read(dioProvider));
});

final authRepositoryProvider = Provider<AuthRepositoryImpl>((ref) {
  return AuthRepositoryImpl(
    remoteDataSource: ref.read(authRemoteDataSourceProvider),
    secureStorage: ref.read(secureStorageProvider),
  );
});

/// True ketika sesi dipulihkan dari cache lokal tanpa koneksi ke server.
/// Saat aktif, fitur online dibatasi — hanya musik lokal yang tersedia.
final isOfflineModeProvider = StateProvider<bool>((ref) => false);

class AuthNotifier extends StateNotifier<AsyncValue<UserEntity?>> {
  final Ref _ref;
  final AuthRepositoryImpl _repository;

  AuthNotifier(this._ref, this._repository)
    : super(const AsyncValue.loading()) {
    _checkAuthStatus();
  }

  Future<void> _checkAuthStatus() async {
    state = const AsyncValue.loading();
    final result = await _repository.getCurrentUser();
    await result.fold(
      (failure) async {
        // Server tidak terjangkau: pulihkan sesi offline jika token & cache ada.
        // 401 sudah menghapus token via interceptor, jadi sesi kedaluwarsa
        // tidak akan ikut dipulihkan di sini.
        final cached = await _repository.getCachedSession();
        _ref.read(isOfflineModeProvider.notifier).state = cached != null;
        state = AsyncValue.data(cached);
      },
      (user) async {
        _ref.read(isOfflineModeProvider.notifier).state = false;
        await _repository.cacheUser(user);
        state = AsyncValue.data(user);
      },
    );
  }

  /// Coba sambung ulang ke server (mis. dari banner mode offline).
  Future<void> retryConnection() => _checkAuthStatus();

  Future<void> login(
    String username,
    String password, {
    required String captchaId,
    required String captchaAnswer,
  }) async {
    // Pertahankan nilai lama (null) agar halaman login/daftar tidak diganti
    // splash saat memproses; isian form & captcha tetap ada bila gagal.
    state = const AsyncValue<UserEntity?>.loading().copyWithPrevious(state);
    final result = await _repository.login(
      username,
      password,
      captchaId: captchaId,
      captchaAnswer: captchaAnswer,
    );
    result.fold(
      (failure) => state = AsyncValue.error(failure, StackTrace.current),
      (token) => _checkAuthStatus(),
    );
  }

  /// Daftar lalu langsung login (memakai captcha yang sudah dijawab di form daftar).
  Future<void> register(
    String username,
    String email,
    String password, {
    required String captchaId,
    required String captchaAnswer,
  }) async {
    // Pertahankan nilai lama (null) agar halaman login/daftar tidak diganti
    // splash saat memproses; isian form & captcha tetap ada bila gagal.
    state = const AsyncValue<UserEntity?>.loading().copyWithPrevious(state);
    final result = await _repository.register(username, email, password);
    result.fold(
      (failure) => state = AsyncValue.error(failure, StackTrace.current),
      (user) => login(
        username,
        password,
        captchaId: captchaId,
        captchaAnswer: captchaAnswer,
      ),
    );
  }

  Future<void> logout() async {
    await _repository.logout();
    _ref.read(isOfflineModeProvider.notifier).state = false;
    state = const AsyncValue.data(null);
  }

  Future<Either<Exception, void>> updateProfile(
    String username, {
    String? email,
  }) async {
    final result = await _repository.updateProfile(username, email: email);
    await result.fold((_) async {}, (user) async {
      await _repository.cacheUser(user);
      state = AsyncValue.data(user);
    });
    return result.map((_) {});
  }

  Future<Either<Exception, void>> uploadProfilePicture(
    List<int> bytes,
    String filename,
  ) async {
    final result = await _repository.uploadProfilePicture(bytes, filename);
    await result.fold((_) async {}, (user) async {
      await _repository.cacheUser(user);
      state = AsyncValue.data(user);
    });
    return result.map((_) {});
  }

  Future<Either<Exception, void>> changePassword(
    String currentPassword,
    String newPassword,
  ) {
    return _repository.changePassword(currentPassword, newPassword);
  }

  Future<Either<Exception, String?>> forgotPassword(String email) {
    return _repository.forgotPassword(email);
  }

  Future<Either<Exception, void>> resetPassword(
    String token,
    String newPassword,
  ) {
    return _repository.resetPassword(token, newPassword);
  }

  Future<Either<Exception, String>> createMcpToken() =>
      _repository.createMcpToken();

  Future<Either<Exception, void>> revokeMcpToken() =>
      _repository.revokeMcpToken();
}

/// Captcha login/daftar; `ref.invalidate` untuk gambar baru (jawaban sekali pakai).
final captchaProvider = FutureProvider.autoDispose<CaptchaEntity>((ref) async {
  final result = await ref.read(authRepositoryProvider).getCaptcha();
  return result.fold((e) => throw e, (c) => c);
});

/// Apakah pendaftaran akun dibuka admin. Gagal dimuat dianggap tertutup.
final registrationOpenProvider = FutureProvider.autoDispose<bool>((ref) async {
  final result = await ref.read(authRepositoryProvider).getRegistrationOpen();
  return result.getOrElse(() => false);
});

/// ID user yang sedang login (null bila belum login).
final currentUserIdProvider = Provider<int?>(
  (ref) => ref.watch(authStateProvider).value?.id,
);

final authStateProvider =
    StateNotifierProvider<AuthNotifier, AsyncValue<UserEntity?>>((ref) {
      return AuthNotifier(ref, ref.read(authRepositoryProvider));
    });
