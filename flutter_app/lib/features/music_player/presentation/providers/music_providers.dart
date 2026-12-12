import 'package:audio_service/audio_service.dart';
import 'package:dartz/dartz.dart' show Either;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../../../../core/web_files/web_files.dart';
import '../../domain/entities/album_entity.dart';
import '../../domain/entities/artist_entity.dart';
import '../../domain/entities/home_feed_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../../domain/entities/local_song_override_entity.dart';
import '../../data/datasources/music_remote_data_source.dart';
import '../../data/datasources/music_local_data_source.dart';
import '../../data/datasources/local_song_override_data_source.dart';
import '../../data/repositories/music_repository_impl.dart';
import '../../domain/usecases/get_online_songs.dart';
import '../../domain/usecases/get_local_songs.dart';
import '../../domain/usecases/get_local_song_overrides.dart';
import '../../domain/usecases/update_local_song_metadata.dart';
import '../../domain/usecases/upload_local_song_to_public.dart';
import '../../domain/usecases/is_local_song_published.dart';

import '../../../../core/network/auth_interceptor.dart';
import '../../../../core/config/app_config.dart';
import '../../../auth/presentation/providers/auth_providers.dart';

// --- Core ---
final dioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: AppConfig.baseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  dio.interceptors.add(AuthInterceptor(ref.read(secureStorageProvider)));
  dio.interceptors.add(LogInterceptor(requestBody: true, responseBody: true));
  return dio;
});

// coverage:ignore-start
final audioPlayerProvider = Provider<AudioPlayer>((ref) => AudioPlayer());
// coverage:ignore-end

// --- Data Sources ---
final remoteDataSourceProvider = Provider<MusicRemoteDataSource>((ref) {
  return MusicRemoteDataSourceImpl(dio: ref.read(dioProvider));
});

final localDataSourceProvider = Provider<MusicLocalDataSource>((ref) {
  return MusicLocalDataSourceImpl();
});

final localSongOverrideDataSourceProvider =
    Provider<LocalSongOverrideDataSource>((ref) {
      return LocalSongOverrideDataSourceImpl();
    });

// --- Repository ---
final musicRepositoryProvider = Provider<MusicRepositoryImpl>((ref) {
  return MusicRepositoryImpl(
    remoteDataSource: ref.read(remoteDataSourceProvider),
    localDataSource: ref.read(localDataSourceProvider),
    overrideDataSource: ref.read(localSongOverrideDataSourceProvider),
  );
});

// --- Use Cases ---
final getOnlineSongsUseCaseProvider = Provider<GetOnlineSongs>((ref) {
  return GetOnlineSongs(ref.read(musicRepositoryProvider));
});

final getLocalSongsUseCaseProvider = Provider<GetLocalSongs>((ref) {
  return GetLocalSongs(ref.read(musicRepositoryProvider));
});

final getLocalSongOverridesUseCaseProvider = Provider<GetLocalSongOverrides>((
  ref,
) {
  return GetLocalSongOverrides(ref.read(musicRepositoryProvider));
});

final updateLocalSongMetadataUseCaseProvider =
    Provider<UpdateLocalSongMetadata>((ref) {
      return UpdateLocalSongMetadata(ref.read(musicRepositoryProvider));
    });

final uploadLocalSongToPublicUseCaseProvider =
    Provider<UploadLocalSongToPublic>((ref) {
      return UploadLocalSongToPublic(ref.read(musicRepositoryProvider));
    });

final isLocalSongPublishedProvider = Provider<IsLocalSongPublished>((ref) {
  return IsLocalSongPublished();
});

// --- State Providers ---
final onlineSongsProvider = FutureProvider<List<SongEntity>>((ref) async {
  final result = await ref.read(getOnlineSongsUseCaseProvider).execute();
  return result.fold((failure) => throw failure, (songs) => songs);
});

/// Beranda personal (statistik + rekomendasi) user yang sedang login.
final homeFeedProvider = FutureProvider<HomeFeedEntity>((ref) async {
  final result = await ref.read(musicRepositoryProvider).getHomeFeed();
  return result.fold((e) => throw e, (feed) => feed);
});

/// Daftar ber-halaman: memuat [pageSize] item pertama saat dibuat, berikutnya
/// lewat [PagedNotifier.loadMore] (mis. saat digulir mendekati akhir).
class Paged<T> {
  final List<T> items;
  final bool hasMore;
  final bool loading;
  final Exception? error;

  const Paged({
    this.items = const [],
    this.hasMore = true,
    this.loading = false,
    this.error,
  });
}

class PagedNotifier<T> extends StateNotifier<Paged<T>> {
  PagedNotifier(this._fetch, {this.pageSize = 30}) : super(Paged<T>()) {
    loadMore();
  }

  final Future<Either<Exception, List<T>>> Function(int skip, int limit) _fetch;
  final int pageSize;

  Future<void> loadMore() async {
    if (state.loading || !state.hasMore) return;
    final items = state.items;
    state = Paged(items: items, loading: true);
    final result = await _fetch(items.length, pageSize);
    if (!mounted) return;
    state = result.fold(
      (e) => Paged(items: items, error: e),
      (page) =>
          Paged(items: [...items, ...page], hasMore: page.length == pageSize),
    );
  }
}

/// Lagu online ber-halaman; [query] kosong = semua lagu (Home), selain itu hasil cari.
final songsPageProvider = StateNotifierProvider.autoDispose
    .family<PagedNotifier<SongEntity>, Paged<SongEntity>, String>((ref, query) {
      if (query.isEmpty) ref.keepAlive();
      final repo = ref.read(musicRepositoryProvider);
      return PagedNotifier(
        (skip, limit) =>
            repo.getSongsPage(skip: skip, limit: limit, query: query),
      );
    });

/// Album ber-halaman; [query] kosong = semua album.
final albumsPageProvider = StateNotifierProvider.autoDispose
    .family<PagedNotifier<AlbumEntity>, Paged<AlbumEntity>, String>((
      ref,
      query,
    ) {
      if (query.isEmpty) ref.keepAlive();
      final repo = ref.read(musicRepositoryProvider);
      return PagedNotifier(
        (skip, limit) =>
            repo.getAlbumsPage(skip: skip, limit: limit, query: query),
        pageSize: 24,
      );
    });

/// Semua lagu dalam satu album (urut sesuai unggahan).
final albumSongsProvider = FutureProvider.autoDispose
    .family<List<SongEntity>, String>((ref, name) async {
      final result = await ref
          .read(musicRepositoryProvider)
          .getAlbumSongs(name);
      return result.fold((e) => throw e, (songs) => songs);
    });

/// Artis ber-halaman, terpopuler dulu; [query] kosong = semua artis.
final artistsPageProvider = StateNotifierProvider.autoDispose
    .family<PagedNotifier<ArtistEntity>, Paged<ArtistEntity>, String>((
      ref,
      query,
    ) {
      if (query.isEmpty) ref.keepAlive();
      final repo = ref.read(musicRepositoryProvider);
      return PagedNotifier(
        (skip, limit) =>
            repo.getArtistsPage(skip: skip, limit: limit, query: query),
        pageSize: 24,
      );
    });

/// Semua lagu seorang artis, terpopuler dulu.
final artistSongsProvider = FutureProvider.autoDispose
    .family<List<SongEntity>, String>((ref, name) async {
      final result = await ref
          .read(musicRepositoryProvider)
          .getArtistSongs(name);
      return result.fold((e) => throw e, (songs) => songs);
    });

/// Profil satu artis (foto, backdrop, deskripsi).
final artistProvider = FutureProvider.autoDispose.family<ArtistEntity, String>((
  ref,
  name,
) async {
  final result = await ref.read(musicRepositoryProvider).getArtist(name);
  return result.fold((e) => throw e, (a) => a);
});

/// Nama semua artis di server (pilihan artis di form upload).
final artistNamesProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  final result = await ref
      .read(musicRepositoryProvider)
      .getArtistsPage(skip: 0, limit: 200);
  final names = result.fold((e) => throw e, (a) => [for (final x in a) x.name]);
  return names..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
});

/// Nama album di server (pilihan album di form edit lagu).
final albumNamesProvider = FutureProvider.autoDispose<List<String>>((
  ref,
) async {
  final result = await ref
      .read(musicRepositoryProvider)
      .getAlbumsPage(skip: 0, limit: 200);
  final names = result.fold((e) => throw e, (a) => [for (final x in a) x.name]);
  return names..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
});

/// Genre yang sudah dipakai (pilihan genre di form upload).
final genresProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  final result = await ref.read(musicRepositoryProvider).getGenres();
  return result.fold((e) => throw e, (g) => g);
});

/// Admin menyimpan profil artis; data artis yang tampil dimuat ulang.
class ArtistActions {
  ArtistActions(this._ref);
  final Ref _ref;

  Future<Either<Exception, ArtistEntity>> update(
    String name, {
    String? description,
    UploadImage? photo,
    UploadImage? backdrop,
  }) async {
    final result = await _ref
        .read(musicRepositoryProvider)
        .updateArtist(
          name,
          description: description,
          photo: photo,
          backdrop: backdrop,
        );
    if (result.isRight()) {
      _ref.invalidate(artistProvider(name));
      _ref.invalidate(artistsPageProvider);
      _ref.invalidate(homeFeedProvider);
    }
    return result;
  }
}

final artistActionsProvider = Provider((ref) => ArtistActions(ref));

/// Muat ulang daftar lagu & album setelah upload/edit/hapus.
/// Dipanggil dengan `refreshCatalog(ref.invalidate)`.
void refreshCatalog(void Function(ProviderOrFamily) invalidate) {
  for (final p in <ProviderOrFamily>[
    onlineSongsProvider,
    songsPageProvider,
    albumsPageProvider,
    albumSongsProvider,
    artistsPageProvider,
    artistSongsProvider,
    artistNamesProvider,
    albumNamesProvider,
    genresProvider,
  ]) {
    invalidate(p);
  }
}

final localSongsProvider = FutureProvider<List<SongEntity>>((ref) async {
  final result = await ref.read(getLocalSongsUseCaseProvider).execute();
  return result.fold((failure) => throw failure, (songs) => songs);
});

final localSongOverridesProvider =
    FutureProvider<List<LocalSongOverrideEntity>>((ref) async {
      final result = await ref
          .read(getLocalSongOverridesUseCaseProvider)
          .call();
      return result.fold((failure) => throw failure, (overrides) => overrides);
    });

/// Nama penyanyi unik (case-insensitive, terurut) dari lagu lokal & online,
/// dipakai untuk saran autocomplete saat mengedit info lagu.
final knownArtistsProvider = Provider<List<String>>((ref) {
  final local = ref.watch(localSongsProvider).valueOrNull ?? const [];
  final online = ref.watch(onlineSongsProvider).valueOrNull ?? const [];
  final seen = <String>{};
  final result = <String>[];
  for (final song in [...local, ...online]) {
    final artist = song.artist.trim();
    if (artist.isEmpty || !seen.add(artist.toLowerCase())) continue;
    result.add(artist);
  }
  result.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return result;
});

// --- Audio Player State ---
final currentSongProvider = StateProvider<SongEntity?>((ref) => null);
final isPlayingProvider = StateProvider<bool>((ref) => false);
final queueProvider = StateProvider<List<SongEntity>>((ref) => []);
final queueIndexProvider = StateProvider<int>((ref) => 0);
final shuffleModeProvider = StateProvider<bool>((ref) => false);
final repeatModeProvider = StateProvider<LoopMode>((ref) => LoopMode.off);
final playbackErrorProvider = StateProvider<String?>((ref) => null);

/// Pushes edited metadata into the live player state so the mini player and
/// player page reflect title/artist/cover changes immediately (without restart).
final applySongMetadataUpdateProvider = Provider<void Function(SongEntity)>((
  ref,
) {
  return (SongEntity updated) {
    final queue = ref.read(queueProvider);
    if (queue.any((s) => s.id == updated.id)) {
      ref.read(queueProvider.notifier).state = [
        for (final s in queue) s.id == updated.id ? updated : s,
      ];
    }
    final current = ref.read(currentSongProvider);
    if (current != null && current.id == updated.id) {
      ref.read(currentSongProvider.notifier).state = updated;
    }
  };
});

// coverage:ignore-start
// Wraps just_audio AudioPlayer (platform plugin) — verified on device.
class AudioPlayerController {
  final AudioPlayer _player;
  final Ref _ref;

  AudioPlayerController(this._player, this._ref) {
    _player.playerStateStream.listen((state) {
      _ref.read(isPlayingProvider.notifier).state = state.playing;
    });
    _player.currentIndexStream.listen((index) {
      if (index == null) return;
      final queue = _ref.read(queueProvider);
      if (index < queue.length) {
        _ref.read(currentSongProvider.notifier).state = queue[index];
        _ref.read(queueIndexProvider.notifier).state = index;
      }
    });
    _player.positionStream.listen(_countPlay);
    if (kIsWeb) _player.positionStream.listen(_advanceBeforeEnd);
    // Surface playback/streaming errors instead of failing silently.
    _player.playbackEventStream.listen(
      (_) {},
      onError: (Object e, StackTrace st) {
        debugPrint("Playback error: $e");
        _recover();
      },
    );
  }

  /// Nomor pemuatan antrean terakhir; pemuatan lama yang tersalip diabaikan.
  int _loadGen = 0;
  bool _recovered = false;

  /// Stream putus di tengah lagu: muat ulang antrean di posisi terakhir sekali.
  /// Gagal lagi → hentikan player supaya tidak tersangkut di sumber rusak.
  Future<void> _recover() async {
    final queue = _ref.read(queueProvider);
    final index = _player.currentIndex;
    if (_recovered || queue.isEmpty || index == null || index >= queue.length) {
      _failPlayback();
      return;
    }
    _recovered = true;
    final gen = ++_loadGen;
    try {
      await _player.setAudioSources(
        await Future.wait(queue.map(_buildSource)),
        initialIndex: index,
        initialPosition: _player.position,
      );
      if (gen != _loadGen) return;
      await _player.play();
    } catch (e) {
      if (gen == _loadGen) _failPlayback();
    }
  }

  void _failPlayback() {
    _player.stop();
    _ref.read(playbackErrorProvider.notifier).state =
        "Tidak bisa memutar lagu. Periksa koneksi internet.";
  }

  /// Indeks antrean yang sudah dihitung sebagai "diputar" pada putaran ini.
  int? _countedIndex;

  /// Catat riwayat putar (statistik & rekomendasi beranda) sekali per putaran,
  /// setelah lagu didengar ≥30 detik, atau ≥ setengah durasi untuk lagu < 1 menit.
  /// Lagu lokal tidak dikirim; gagal/offline diabaikan.
  void _countPlay(Duration pos) {
    final index = _player.currentIndex;
    if (index == null) return;
    if (pos < const Duration(seconds: 1)) {
      if (_countedIndex == index) _countedIndex = null; // diulang dari awal
      return;
    }
    if (_countedIndex == index) return;
    final total = _player.duration ?? Duration.zero;
    final threshold =
        total > Duration.zero && total < const Duration(minutes: 1)
        ? total ~/ 2
        : const Duration(seconds: 30);
    if (pos < threshold) return;
    _countedIndex = index;
    final queue = _ref.read(queueProvider);
    if (index < queue.length && !queue[index].isLocal) {
      _ref.read(musicRepositoryProvider).recordPlay(queue[index].id);
    }
  }

  /// Indeks yang sudah dipindah lebih awal oleh [_advanceBeforeEnd].
  int? _advancedIndex;

  /// Web (browser HP): pindah ke lagu berikut ~1 detik sebelum habis, selagi
  /// audio masih berbunyi. Kalau menunggu event `ended`, elemen audio sempat
  /// berhenti dan Chrome Android (layar mati/latar) membekukan halaman, jadi
  /// lagu berikut tak pernah dimulai.
  void _advanceBeforeEnd(Duration pos) {
    final index = _player.currentIndex;
    final total = _player.duration;
    if (index == null || total == null || total <= Duration.zero) return;
    if (pos < const Duration(seconds: 1)) {
      if (_advancedIndex == index) _advancedIndex = null; // lagu dimulai ulang
      return;
    }
    if (_advancedIndex == index ||
        !_player.playing ||
        _player.loopMode == LoopMode.one ||
        !_player.hasNext ||
        total - pos > const Duration(seconds: 1)) {
      return;
    }
    _advancedIndex = index;
    _player.seekToNext();
  }

  Future<AudioSource> _buildSource(SongEntity song) async {
    final Uri uri;
    if (isOpfsPath(song.uri)) {
      final (dir, name) = splitOpfsPath(song.uri);
      uri = Uri.parse(await webFileUrl(dir, name));
    } else {
      uri = song.isLocal ? Uri.file(song.uri) : Uri.parse(song.uri);
    }
    return AudioSource.uri(
      uri,
      tag: MediaItem(
        id: song.id,
        title: song.title,
        artist: song.artist,
        album: song.album,
        artUri: song.coverImagePath != null
            ? Uri.file(song.coverImagePath!)
            : (song.coverImageUrl != null
                  ? Uri.tryParse(song.coverImageUrl!)
                  : null),
      ),
    );
  }

  Future<void> playQueue(List<SongEntity> songs, int startIndex) async {
    if (songs.isEmpty) return;
    final gen = ++_loadGen;
    _recovered = false;
    try {
      _ref.read(playbackErrorProvider.notifier).state = null;
      // Bersihkan sumber lama (bisa sedang error/macet) sebelum memuat yang baru.
      await _player.stop();
      final sources = await Future.wait(songs.map(_buildSource));
      if (gen != _loadGen) return;
      await _player.setAudioSources(sources, initialIndex: startIndex);
      if (gen != _loadGen) return;
      // Antrean baru baru dipakai UI setelah sumbernya benar-benar termuat,
      // supaya lagu yang tampil selalu sama dengan yang terdengar.
      _ref.read(queueProvider.notifier).state = songs;
      _ref.read(queueIndexProvider.notifier).state = startIndex;
      _ref.read(currentSongProvider.notifier).state = songs[startIndex];
      await _player.setVolume(1.0);
      await _player.play();
    } catch (e) {
      if (gen != _loadGen) return; // tersalip pemuatan yang lebih baru
      debugPrint("Error playing queue: $e");
      _failPlayback();
    }
  }

  Future<void> playSong(SongEntity song) async {
    final queue = _ref.read(queueProvider);
    final idx = queue.indexWhere((s) => s.id == song.id);
    if (idx != -1) {
      await _player.seek(Duration.zero, index: idx);
      await _player.play();
    } else {
      await playQueue([song], 0);
    }
  }

  Future<void> skipNext() async {
    await _player.seekToNext();
  }

  Future<void> skipPrevious() async {
    await _player.seekToPrevious();
  }

  Future<void> toggleShuffle() async {
    final current = _ref.read(shuffleModeProvider);
    await _player.setShuffleModeEnabled(!current);
    _ref.read(shuffleModeProvider.notifier).state = !current;
  }

  Future<void> toggleRepeat() async {
    final current = _ref.read(repeatModeProvider);
    final next = switch (current) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      _ => LoopMode.off,
    };
    await _player.setLoopMode(next);
    _ref.read(repeatModeProvider.notifier).state = next;
  }

  Future<void> pause() async => _player.pause();
  Future<void> resume() async => _player.play();
}

final audioPlayerControllerProvider = Provider<AudioPlayerController>((ref) {
  return AudioPlayerController(ref.read(audioPlayerProvider), ref);
});
// coverage:ignore-end
