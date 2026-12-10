import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../providers/music_providers.dart';
import '../widgets/album_card.dart';
import 'artist_page.dart' show CardRow;
import '../widgets/paged_sliver.dart';
import '../widgets/song_tile.dart';

/// Cari lagu & album (judul, artis, album, genre) di server, hasil per halaman.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => setState(() => _query = text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.sizeOf(context).width >= Breakpoints.tablet
        ? 32.0
        : 16.0;
    final q = _query;
    return Scaffold(
      appBar: AppBar(
        // Tab utama (tanpa tombol kembali): jarak kiri = kanan = tepi konten.
        titleSpacing: pad,
        toolbarHeight: 72,
        title: TextField(
          controller: _controller,
          autofocus: MediaQuery.sizeOf(context).width >= Breakpoints.rail,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: (t) => setState(() => _query = t.trim()),
          decoration: InputDecoration(
            hintText: 'Cari lagu, artis, album, genre…',
            prefixIcon: const Icon(Icons.search_rounded),
            isDense: true,
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Hapus',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      _controller.clear();
                      setState(() => _query = '');
                    },
                  ),
          ),
        ),
      ),
      body: q.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Ketik judul lagu, nama artis, album, atau genre.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : _Results(query: q, pad: pad),
    );
  }
}

class _Results extends ConsumerWidget {
  const _Results({required this.query, required this.pad});
  final String query;
  final double pad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = ref.watch(albumsPageProvider(query));
    final songs = ref.watch(songsPageProvider(query));
    final artists = ref.watch(artistsPageProvider(query));
    final nothing =
        !artists.hasMore &&
        artists.items.isEmpty &&
        !albums.hasMore &&
        !songs.hasMore &&
        albums.items.isEmpty &&
        songs.items.isEmpty &&
        albums.error == null &&
        songs.error == null;
    if (nothing) {
      return Center(child: Text('Tidak ada hasil untuk "$query"'));
    }
    Widget header(String title) => SliverPadding(
      padding: EdgeInsets.fromLTRB(pad, 20, pad, 12),
      sliver: SliverToBoxAdapter(
        child: Text(title, style: Theme.of(context).textTheme.titleLarge),
      ),
    );
    return CustomScrollView(
      slivers: [
        if (artists.items.isNotEmpty) ...[
          header('Artis'),
          SliverToBoxAdapter(
            child: CardRow(
              pad: pad - 10,
              cardWidth: 160,
              children: [for (final a in artists.items) ArtistCard(artist: a)],
            ),
          ),
        ],
        if (albums.items.isNotEmpty) ...[
          header('Album'),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 230,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: pad),
                itemCount: albums.items.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, i) {
                  if (i == albums.items.length - 1 && albums.hasMore) {
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => ref
                          .read(albumsPageProvider(query).notifier)
                          .loadMore(),
                    );
                  }
                  return SizedBox(
                    width: 170,
                    child: AlbumCard(album: albums.items[i]),
                  );
                },
              ),
            ),
          ),
        ],
        header('Lagu'),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad - 8, 0, pad - 8, 24),
          sliver: PagedSliver(
            state: songs,
            onLoadMore: () =>
                ref.read(songsPageProvider(query).notifier).loadMore(),
            itemBuilder: (_, _, song) =>
                SongTile(song: song, queue: songs.items),
            empty: const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Tidak ada lagu yang cocok'),
            ),
          ),
        ),
      ],
    );
  }
}
