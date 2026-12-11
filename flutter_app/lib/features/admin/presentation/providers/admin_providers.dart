import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../auth/domain/entities/user_entity.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../music_player/presentation/providers/music_providers.dart';
import '../../data/datasources/admin_remote_data_source.dart';
import '../../domain/entities/admin_song_page.dart';
import '../../domain/entities/ai_config_entity.dart';
import '../../data/repositories/admin_repository_impl.dart';

final adminRemoteDataSourceProvider = Provider<AdminRemoteDataSource>((ref) {
  return AdminRemoteDataSourceImpl(dio: ref.read(dioProvider));
});

final adminRepositoryProvider = Provider<AdminRepositoryImpl>((ref) {
  return AdminRepositoryImpl(
    remoteDataSource: ref.read(adminRemoteDataSourceProvider),
  );
});

final allUsersProvider = FutureProvider.autoDispose<List<UserEntity>>((
  ref,
) async {
  // Akun sendiri dikelola lewat Profil, jadi tidak ikut ditampilkan.
  final me = ref.watch(currentUserIdProvider);
  final result = await ref.read(adminRepositoryProvider).getAllUsers();
  return result.fold(
    (failure) => throw failure,
    (users) => users.where((u) => u.id != me).toList(),
  );
});

final unverifiedUsersProvider = FutureProvider.autoDispose<List<UserEntity>>((
  ref,
) async {
  final result = await ref.read(adminRepositoryProvider).getUnverifiedUsers();
  return result.fold((failure) => throw failure, (users) => users);
});

/// Lagu per halaman di Kelola Lagu.
const adminSongsPageSize = 20;

/// Halaman [page] (mulai 0) daftar lagu admin untuk kata kunci [query].
final adminSongsProvider = FutureProvider.autoDispose
    .family<AdminSongPage, ({int page, String query})>((ref, key) async {
      final result = await ref
          .read(adminRepositoryProvider)
          .getSongs(
            skip: key.page * adminSongsPageSize,
            limit: adminSongsPageSize,
            query: key.query,
          );
      return result.fold((failure) => throw failure, (page) => page);
    });

final aiConfigProvider = FutureProvider.autoDispose<AiConfig>((ref) async {
  final result = await ref.read(adminRepositoryProvider).getAiConfig();
  return result.fold((failure) => throw failure, (config) => config);
});

final aiUsersProvider = FutureProvider.autoDispose<List<AiUserStatus>>((
  ref,
) async {
  final result = await ref.read(adminRepositoryProvider).getAiUsers();
  return result.fold((failure) => throw failure, (users) => users);
});
