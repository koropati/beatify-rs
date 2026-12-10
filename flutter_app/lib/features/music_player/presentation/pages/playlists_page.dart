import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/playlist_entity.dart';
import '../providers/music_providers.dart';
import '../providers/playlist_providers.dart';
import '../widgets/album_card.dart';
import '../widgets/paged_sliver.dart';
import '../widgets/playlist_widgets.dart';
import 'library_page.dart';
import 'playlist_detail_page.dart';

enum _Filter { playlist, album, device }

/// "Koleksi Kamu": Lagu Disukai + playlist, album, dan musik di perangkat.
class CollectionPage extends ConsumerStatefulWidget {
  const CollectionPage({super.key});

  @override
  ConsumerState<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends ConsumerState<CollectionPage> {
  _Filter _filter = _Filter.playlist;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.sizeOf(context).width >= Breakpoints.tablet
        ? 32.0
        : 16.0;
    const labels = {
      _Filter.playlist: 'Playlist',
      _Filter.album: 'Album',
      _Filter.device: 'Perangkat',
    };
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(pad, 20, pad - 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Koleksi Kamu',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Buat playlist',
                    icon: const Icon(Icons.add_rounded),
                    onPressed: () => createPlaylist(context, ref),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 4, pad, 8),
            child: Wrap(
              spacing: 8,
              children: [
                for (final f in _Filter.values)
                  ChoiceChip(
                    label: Text(labels[f]!),
                    selected: _filter == f,
                    showCheckmark: false,
                    shape: const StadiumBorder(),
                    onSelected: (_) => setState(() => _filter = f),
                  ),
              ],
            ),
          ),
          Expanded(
            child: switch (_filter) {
              _Filter.playlist => _Playlists(pad: pad),
              _Filter.album => _Albums(pad: pad),
              _Filter.device => const LibraryPage(),
            },
          ),
        ],
      ),
    );
  }
}

class _Playlists extends ConsumerWidget {
  const _Playlists({required this.pad});
  final double pad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider);
    final liked = ref.watch(likedSongsProvider).valueOrNull ?? const [];
    final grid = MediaQuery.sizeOf(context).width >= Breakpoints.tablet;

    void openLiked() => Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const LikedSongsPage()));

    final likedTile = grid
        ? _LikedBanner(count: liked.length, onTap: openLiked)
        : _Row(
            cover: const LikedCover(size: 64),
            title: 'Lagu Disukai',
            subtitle: 'Playlist • ${liked.length} lagu',
            onTap: openLiked,
          );

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(playlistsProvider);
        await ref.read(likedSongsProvider.notifier).load();
      },
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, 8, pad, grid ? 16 : 0),
            sliver: SliverToBoxAdapter(child: likedTile),
          ),
          ...playlists.when(
            loading: () => const [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
            ],
            error: (e, _) => [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(pad),
                  child: Text(errorMessage(e)),
                ),
              ),
            ],
            data: (list) => [
              if (list.isEmpty)
                SliverPadding(
                  padding: EdgeInsets.all(pad),
                  sliver: SliverToBoxAdapter(
                    child: _CreateHint(
                      onTap: () => createPlaylist(context, ref),
                    ),
                  ),
                )
              else if (grid)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  sliver: SliverGrid.builder(
                    gridDelegate: albumGridDelegate,
                    itemCount: list.length,
                    itemBuilder: (_, i) => _PlaylistCard(playlist: list[i]),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  sliver: SliverList.builder(
                    itemCount: list.length,
                    itemBuilder: (_, i) => _Row(
                      cover: PlaylistCover(playlist: list[i], size: 64),
                      title: list[i].name,
                      subtitle: 'Playlist • ${list[i].songs.length} lagu',
                      onTap: () => openPlaylist(context, list[i].id),
                    ),
                  ),
                ),
            ],
          ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
        ],
      ),
    );
  }
}

/// Kartu besar "Lagu Disukai" (layar lebar), seperti di Spotify.
class _LikedBanner extends ConsumerWidget {
  const _LikedBanner({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = (ref.watch(likedSongsProvider).valueOrNull ?? const [])
        .take(6)
        .map((s) => '${s.artist} — ${s.title}')
        .join('  •  ');
    return Material(
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        height: 220,
        decoration: const BoxDecoration(gradient: likedGradient),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: Text(
                      preview.isEmpty
                          ? 'Tekan ikon hati pada lagu untuk menyimpannya di sini.'
                          : preview,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Lagu Disukai',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$count lagu disukai',
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({required this.playlist});
  final PlaylistEntity playlist;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        hoverColor: AppColors.surfaceHigh,
        onTap: () => openPlaylist(context, playlist.id),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: PlaylistCover(playlist: playlist, radius: 10),
              ),
              const SizedBox(height: 10),
              Text(
                playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                playlist.songs.isEmpty
                    ? 'Playlist kosong'
                    : '${playlist.songs.length} lagu • ${formatTotal(playlist.totalSeconds)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final Widget cover;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            cover,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateHint extends StatelessWidget {
  const _CreateHint({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Buat playlist pertamamu',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          const Text('Gampang kok, kami bantu.'),
          const SizedBox(height: 16),
          FilledButton(onPressed: onTap, child: const Text('Buat playlist')),
        ],
      ),
    );
  }
}

class _Albums extends ConsumerWidget {
  const _Albums({required this.pad});
  final double pad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(albumsPageProvider(''));
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad, 8, pad, 24),
          sliver: PagedSliver(
            state: state,
            onLoadMore: () =>
                ref.read(albumsPageProvider('').notifier).loadMore(),
            gridDelegate: albumGridDelegate,
            itemBuilder: (_, _, album) => AlbumCard(album: album),
            empty: const Center(child: Text('Belum ada album')),
          ),
        ),
      ],
    );
  }
}
