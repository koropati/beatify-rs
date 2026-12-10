import 'package:dartz/dartz.dart' show Either;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../domain/entities/playlist_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../../domain/repositories/music_repository.dart';
import 'music_providers.dart';

/// Pesan error untuk ditampilkan ke user (tanpa awalan "Exception: ").
String errorMessage(Object e) => e.toString().replaceAll('Exception: ', '');

/// Playlist server milik user yang sedang login (dimuat ulang saat ganti user).
final playlistsProvider = FutureProvider<List<PlaylistEntity>>((ref) async {
  ref.watch(currentUserIdProvider);
  final result = await ref.read(musicRepositoryProvider).getPlaylists();
  return result.fold((e) => throw e, (p) => p);
});

/// Satu playlist dari [playlistsProvider]; null bila sudah dihapus.
final playlistByIdProvider = Provider.family<AsyncValue<PlaylistEntity?>, int>(
  (ref, id) => ref
      .watch(playlistsProvider)
      .whenData((list) => list.where((p) => p.id == id).firstOrNull),
);

/// Ubah playlist; daftar playlist dimuat ulang setelah berhasil.
class PlaylistActions {
  PlaylistActions(this._ref);
  final Ref _ref;

  MusicRepository get _repo => _ref.read(musicRepositoryProvider);

  Future<Either<Exception, T>> _refresh<T>(
    Future<Either<Exception, T>> action,
  ) async {
    final result = await action;
    if (result.isRight()) _ref.invalidate(playlistsProvider);
    return result;
  }

  Future<Either<Exception, PlaylistEntity>> create(String name) =>
      _refresh(_repo.createPlaylist(name.trim()));

  Future<Either<Exception, PlaylistEntity>> rename(int id, String name) =>
      _refresh(_repo.renamePlaylist(id, name.trim()));

  Future<Either<Exception, void>> delete(int id) =>
      _refresh(_repo.deletePlaylist(id));

  Future<Either<Exception, PlaylistEntity>> addSong(int id, String songId) =>
      _refresh(_repo.addToPlaylist(id, songId));

  Future<Either<Exception, PlaylistEntity>> removeSong(int id, String songId) =>
      _refresh(_repo.removeFromPlaylist(id, songId));
}

final playlistActionsProvider = Provider((ref) => PlaylistActions(ref));

/// "Lagu Disukai": terbaru disukai di atas. Suka/batal suka bersifat optimistis.
class LikedSongsNotifier extends StateNotifier<AsyncValue<List<SongEntity>>> {
  LikedSongsNotifier(this._repo) : super(const AsyncLoading()) {
    load();
  }

  final MusicRepository _repo;

  Future<void> load() async {
    final result = await _repo.getLikedSongs();
    if (!mounted) return;
    state = result.fold(
      (e) => AsyncError(e, StackTrace.current),
      AsyncData.new,
    );
  }

  /// Balik status suka [song]; dikembalikan seperti semula bila server gagal.
  /// Hasil: status suka yang baru.
  Future<Either<Exception, bool>> toggle(SongEntity song) async {
    final before = state.valueOrNull ?? const <SongEntity>[];
    final like = !before.any((s) => s.id == song.id);
    state = AsyncData(
      like ? [song, ...before] : [...before.where((s) => s.id != song.id)],
    );
    final result = await _repo.setLiked(song.id, like);
    if (result.isLeft() && mounted) state = AsyncData(before);
    return result.map((_) => like);
  }
}

final likedSongsProvider =
    StateNotifierProvider<LikedSongsNotifier, AsyncValue<List<SongEntity>>>((
      ref,
    ) {
      ref.watch(currentUserIdProvider);
      return LikedSongsNotifier(ref.read(musicRepositoryProvider));
    });

/// ID lagu yang disukai, untuk ikon hati.
final likedIdsProvider = Provider<Set<String>>(
  (ref) => {
    for (final s in ref.watch(likedSongsProvider).valueOrNull ?? const []) s.id,
  },
);
