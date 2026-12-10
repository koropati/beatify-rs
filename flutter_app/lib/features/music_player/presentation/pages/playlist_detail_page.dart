import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../domain/entities/home_feed_entity.dart';
import '../../domain/entities/playlist_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../providers/music_providers.dart';
import '../providers/playlist_providers.dart';
import '../widgets/playlist_widgets.dart';
import '../widgets/song_cover.dart';
import '../widgets/song_tile.dart';

/// "1 jam 5 mnt" / "12 mnt".
String formatTotal(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60;
  return h > 0 ? '$h jam $m mnt' : '$m mnt';
}

/// Halaman playlist server: putar, acak, ganti nama, hapus, kelola lagu.
class PlaylistDetailPage extends ConsumerWidget {
  const PlaylistDetailPage({super.key, required this.playlistId});
  final int playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(playlistByIdProvider(playlistId))
        .when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => Scaffold(
            appBar: AppBar(),
            body: Center(child: Text(errorMessage(e))),
          ),
          data: (p) => p == null
              ? Scaffold(
                  appBar: AppBar(),
                  body: const Center(child: Text('Playlist tidak ditemukan')),
                )
              : _CollectionView(
                  title: p.name,
                  cover: PlaylistCover(playlist: p, radius: 8),
                  tint: AppColors.accentDeep,
                  songs: p.songs,
                  playlist: p,
                  emptyText:
                      'Playlist ini masih kosong. Cari lagu di bawah '
                      'atau pakai menu ⋯ pada lagu mana pun.',
                  menu: _PlaylistMenu(playlist: p),
                  footer: _FindSongs(playlist: p),
                ),
        );
  }
}

/// Mix dari beranda (dibuat server dari statistik dengar user).
class MixPage extends StatelessWidget {
  const MixPage({super.key, required this.mix});
  final HomeSection mix;

  @override
  Widget build(BuildContext context) {
    return _CollectionView(
      label: 'Mix',
      title: mix.title,
      cover: PlaylistCover(
        playlist: PlaylistEntity(id: 0, name: mix.title, songs: mix.songs),
        radius: 8,
      ),
      tint: AppColors.secondary,
      songs: mix.songs,
      emptyText: '',
      showOwner: false,
    );
  }
}

/// Halaman "Lagu Disukai".
class LikedSongsPage extends ConsumerWidget {
  const LikedSongsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liked = ref.watch(likedSongsProvider);
    return liked.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: TextButton.icon(
            onPressed: () => ref.read(likedSongsProvider.notifier).load(),
            icon: const Icon(Icons.refresh_rounded),
            label: Text('${errorMessage(e)} — coba lagi'),
          ),
        ),
      ),
      data: (songs) => _CollectionView(
        title: 'Lagu Disukai',
        cover: const LikedCover(radius: 8),
        tint: const Color(0xFF3730A3),
        songs: songs,
        emptyText:
            'Lagu yang kamu sukai muncul di sini. Tekan ikon hati pada lagu.',
      ),
    );
  }
}

class _CollectionView extends ConsumerWidget {
  const _CollectionView({
    this.label = 'Playlist',
    this.showOwner = true,
    required this.title,
    required this.cover,
    required this.tint,
    required this.songs,
    required this.emptyText,
    this.playlist,
    this.menu,
    this.footer,
  });

  final String label;
  final bool showOwner;
  final String title;
  final Widget cover;
  final Color tint;
  final List<SongEntity> songs;
  final String emptyText;
  final PlaylistEntity? playlist;
  final Widget? menu;
  final Widget? footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= Breakpoints.tablet;
    final pad = wide ? 32.0 : 16.0;
    final user = showOwner
        ? ref.watch(authStateProvider).value?.username
        : null;
    final total = songs.fold(0, (sum, s) => sum + s.duration);
    final meta = [
      ?user,
      '${songs.length} lagu${songs.isEmpty ? '' : ', ${formatTotal(total)}'}',
    ].join(' • ');
    final player = ref.read(audioPlayerControllerProvider);

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.text,
            fontSize: wide ? (width >= Breakpoints.desktop ? 56 : 40) : 26,
            fontWeight: FontWeight.w900,
            letterSpacing: -1,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 8),
        Text(meta, style: const TextStyle(color: AppColors.text)),
      ],
    );

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: Color.lerp(tint, AppColors.background, 0.4),
            title: Text(title),
          ),
          SliverToBoxAdapter(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.lerp(tint, AppColors.background, 0.4)!,
                    AppColors.background,
                  ],
                ),
              ),
              padding: EdgeInsets.fromLTRB(pad, 8, pad, 16),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        SizedBox.square(
                          dimension: width >= Breakpoints.desktop ? 220 : 170,
                          child: _shadow(cover),
                        ),
                        const SizedBox(width: 24),
                        Expanded(child: info),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: SizedBox.square(
                            dimension: (width * 0.55).clamp(140, 240),
                            child: _shadow(cover),
                          ),
                        ),
                        const SizedBox(height: 20),
                        info,
                      ],
                    ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, 0, pad - 8, 8),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  IconButton.filled(
                    tooltip: 'Putar',
                    iconSize: 32,
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(56),
                    ),
                    onPressed: songs.isEmpty
                        ? null
                        : () => player.playQueue(songs, 0),
                    icon: const Icon(Icons.play_arrow_rounded),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Putar acak',
                    iconSize: 28,
                    onPressed: songs.isEmpty
                        ? null
                        : () => player.playQueue([...songs]..shuffle(), 0),
                    icon: const Icon(Icons.shuffle_rounded),
                  ),
                  ?menu,
                ],
              ),
            ),
          ),
          if (songs.isEmpty)
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: 16),
              sliver: SliverToBoxAdapter(child: Text(emptyText)),
            )
          else
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: pad - 8),
              sliver: SliverList.builder(
                itemCount: songs.length,
                itemBuilder: (_, i) =>
                    SongTile(song: songs[i], queue: songs, playlist: playlist),
              ),
            ),
          if (footer != null)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pad, 32, pad, 0),
              sliver: SliverToBoxAdapter(child: footer),
            ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
        ],
      ),
    );
  }

  Widget _shadow(Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(8),
      boxShadow: const [
        BoxShadow(color: Colors.black54, blurRadius: 32, offset: Offset(0, 8)),
      ],
    ),
    child: child,
  );
}

class _PlaylistMenu extends ConsumerWidget {
  const _PlaylistMenu({required this.playlist});
  final PlaylistEntity playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(playlistActionsProvider);
    Future<void> rename() async {
      final name = await showPlaylistNameDialog(
        context,
        initial: playlist.name,
      );
      if (name == null || name == playlist.name) return;
      final r = await actions.rename(playlist.id, name);
      if (context.mounted) {
        r.leftMap((e) => showSnack(context, errorMessage(e)));
      }
    }

    Future<void> delete() async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Hapus playlist?'),
          content: Text(
            '"${playlist.name}" akan dihapus. Lagu di dalamnya tidak ikut terhapus.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.black,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      final r = await actions.delete(playlist.id);
      if (!context.mounted) return;
      r.fold((e) => showSnack(context, errorMessage(e)), (_) {
        showSnack(context, 'Playlist dihapus');
        Navigator.of(context).maybePop();
      });
    }

    return PopupMenuButton<VoidCallback>(
      tooltip: 'Opsi playlist',
      icon: const Icon(Icons.more_horiz_rounded, size: 28),
      onSelected: (a) => a(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: rename,
          child: const ListTile(
            leading: Icon(Icons.edit_rounded),
            title: Text('Ganti nama'),
          ),
        ),
        PopupMenuItem(
          value: delete,
          child: const ListTile(
            leading: Icon(Icons.delete_outline_rounded),
            title: Text('Hapus playlist'),
          ),
        ),
      ],
    );
  }
}

/// Cari lagu lalu tambahkan ke playlist; tanpa kata kunci tampil saran lagu.
class _FindSongs extends ConsumerStatefulWidget {
  const _FindSongs({required this.playlist});
  final PlaylistEntity playlist;

  @override
  ConsumerState<_FindSongs> createState() => _FindSongsState();
}

class _FindSongsState extends ConsumerState<_FindSongs> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.playlist;
    final results = ref.watch(songsPageProvider(_query));
    final songs = results.items
        .where((s) => !p.contains(s.id))
        .take(_query.isEmpty ? 8 : 30)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _query.isEmpty && p.songs.isNotEmpty
              ? 'Saran lagu'
              : 'Cari lagu untuk playlist ini',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: TextField(
            controller: _controller,
            decoration: const InputDecoration(
              hintText: 'Cari lagu atau artis',
              prefixIcon: Icon(Icons.search_rounded),
              isDense: true,
            ),
            onChanged: (t) {
              _debounce?.cancel();
              _debounce = Timer(
                const Duration(milliseconds: 350),
                () => setState(() => _query = t.trim()),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        if (results.loading && songs.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: CircularProgressIndicator(),
          )
        else if (songs.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Tidak ada lagu untuk ditambahkan'),
          ),
        for (final song in songs)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                SongCover(url: song.coverImageUrl, size: 44, radius: 6),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
                OutlinedButton(
                  onPressed: () async {
                    final r = await ref
                        .read(playlistActionsProvider)
                        .addSong(p.id, song.id);
                    if (context.mounted) {
                      r.fold(
                        (e) => showSnack(context, errorMessage(e)),
                        (_) {},
                      );
                    }
                  },
                  child: const Text('Tambah'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
