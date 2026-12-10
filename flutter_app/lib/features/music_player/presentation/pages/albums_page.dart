import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/max_width.dart';
import '../providers/music_providers.dart';
import '../widgets/album_card.dart';
import '../widgets/mini_player.dart';
import '../widgets/paged_sliver.dart';

/// Semua album, dimuat per halaman saat digulir.
class AlbumsPage extends ConsumerWidget {
  const AlbumsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(albumsPageProvider(''));
    final pad = MediaQuery.sizeOf(context).width >= Breakpoints.tablet
        ? 32.0
        : 16.0;
    return Scaffold(
      appBar: AppBar(title: const Text('Semua album')),
      bottomNavigationBar: const MiniPlayer(),
      body: MaxWidth(
        width: 1280,
        child: CustomScrollView(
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
        ),
      ),
    );
  }
}
