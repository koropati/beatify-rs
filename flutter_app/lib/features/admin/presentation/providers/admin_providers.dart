import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../auth/domain/entities/user_entity.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../music_player/domain/entities/song_entity.dart';
import '../../../music_player/presentation/providers/music_providers.dart';
import '../../data/datasources/admin_remote_data_source.dart';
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

final allSongsAdminProvider = FutureProvider.autoDispose<List<SongEntity>>((
  ref,
) async {
  final result = await ref.read(adminRepositoryProvider).getAllSongs();
  return result.fold((failure) => throw failure, (songs) => songs);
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

/// Pilihan nama artis & album di form edit lagu, dari semua lagu (unik, terurut).
final songFieldOptionsProvider = Provider.autoDispose
    .family<List<String>, String>((ref, field) {
      final songs = ref.watch(allSongsAdminProvider).valueOrNull ?? const [];
      final seen = <String>{};
      final out = <String>[
        for (final s in songs)
          if ((field == 'album' ? s.album : s.artist)?.trim() case final v?
              when v.isNotEmpty && seen.add(v.toLowerCase()))
            v,
      ];
      return out..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    });
