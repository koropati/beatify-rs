import 'dart:math';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/music_providers.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../widgets/mini_player.dart';
import '../widgets/song_cover.dart';
import '../widgets/song_tile.dart';
import 'albums_page.dart';
import 'search_page.dart';
import '../widgets/album_card.dart';
import '../widgets/paged_sliver.dart';
import 'library_page.dart';
import 'playlists_page.dart';
import 'playlist_detail_page.dart';
import '../providers/playlist_providers.dart';
import '../widgets/playlist_widgets.dart';
import 'upload_song_page.dart';
import '../../../reading_book/presentation/pages/reading_book_page.dart';
import '../../../admin/presentation/pages/admin_dashboard_page.dart';
import '../../../auth/presentation/pages/profile_page.dart';
import '../../domain/entities/home_feed_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../../../../core/theme/app_theme.dart';

typedef _Dest = ({IconData icon, IconData selected, String label, Widget page});

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  String _selected = 'Home';

  /// Navigator per tab: halaman detail (playlist, album, …) terbuka di area
  /// konten sehingga sidebar/bottom nav dan pemutar tetap terlihat.
  final _navKeys = <String, GlobalKey<NavigatorState>>{};

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).value;
    final isOffline = ref.watch(isOfflineModeProvider);
    final showAdmin = user?.role == 'admin' && !isOffline;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= Breakpoints.rail;

    ref.listen(playbackErrorProvider, (prev, next) {
      if (next != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next), backgroundColor: AppColors.danger),
        );
        ref.read(playbackErrorProvider.notifier).state = null;
      }
    });

    // Bottom nav maksimal 5 item: di HP, Users dibuka dari tombol di header Home
    // dan musik perangkat dari Koleksi.
    final List<_Dest> dests = isOffline
        ? [
            (
              icon: Icons.phone_android_outlined,
              selected: Icons.phone_android_rounded,
              label: 'Perangkat',
              page: const LibraryPage(),
            ),
            (
              icon: Icons.menu_book_outlined,
              selected: Icons.menu_book_rounded,
              label: 'Baca',
              page: const ReadingBookPage(),
            ),
          ]
        : [
            (
              icon: Icons.home_outlined,
              selected: Icons.home_rounded,
              label: 'Home',
              page: const _HomeContent(),
            ),
            (
              icon: Icons.search_rounded,
              selected: Icons.manage_search_rounded,
              label: 'Cari',
              page: const SearchPage(),
            ),
            (
              icon: Icons.library_music_outlined,
              selected: Icons.library_music_rounded,
              label: 'Koleksi',
              page: const CollectionPage(),
            ),
            (
              icon: Icons.menu_book_outlined,
              selected: Icons.menu_book_rounded,
              label: 'Baca',
              page: const ReadingBookPage(),
            ),
            if (showAdmin && wide)
              (
                icon: Icons.group_outlined,
                selected: Icons.group_rounded,
                label: 'Users',
                page: const AdminDashboardPage(),
              ),
            (
              icon: Icons.person_outline_rounded,
              selected: Icons.person_rounded,
              label: 'Profil',
              page: const ProfilePage(),
            ),
          ];
    // Tab yang hilang (mis. masuk mode offline) → tab pertama.
    final index = max(0, dests.indexWhere((d) => d.label == _selected));
    final dest = dests[index];
    final navKey = _navKeys.putIfAbsent(
      dest.label,
      GlobalKey<NavigatorState>.new,
    );

    void select(int i) {
      if (i == index) {
        // Ketuk tab aktif → kembali ke halaman awalnya.
        navKey.currentState?.popUntil((r) => r.isFirst);
        return;
      }
      // Kembali ke Home → muat ulang rekomendasi dari riwayat putar terbaru.
      if (dests[i].label == 'Home') ref.invalidate(homeFeedProvider);
      setState(() => _selected = dests[i].label);
    }

    final content = Column(
      children: [
        if (isOffline) const _OfflineBanner(),
        Expanded(
          child: NavigatorPopHandler(
            onPopWithResult: (_) => navKey.currentState?.maybePop(),
            child: Navigator(
              key: navKey,
              onGenerateRoute: (_) =>
                  MaterialPageRoute(builder: (_) => dest.page),
            ),
          ),
        ),
      ],
    );

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: wide
                ? Row(
                    children: [
                      _Sidebar(
                        dests: dests,
                        selected: index,
                        onSelect: select,
                        navigator: navKey,
                        showLibrary: !isOffline,
                      ),
                      Expanded(child: content),
                    ],
                  )
                : content,
          ),
          const MiniPlayer(),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: index,
              onDestinationSelected: select,
              destinations: [
                for (final d in dests)
                  NavigationDestination(
                    icon: Icon(d.icon),
                    selectedIcon: Icon(d.selected),
                    label: d.label,
                  ),
              ],
            ),
    );
  }
}

/// Sidebar layar lebar: menu utama, Buat Playlist, Lagu Disukai, daftar playlist.
class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.dests,
    required this.selected,
    required this.onSelect,
    required this.navigator,
    required this.showLibrary,
  });

  final List<_Dest> dests;
  final int selected;
  final ValueChanged<int> onSelect;
  final GlobalKey<NavigatorState> navigator;
  final bool showLibrary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void push(Widget page) =>
        navigator.currentState?.push(MaterialPageRoute(builder: (_) => page));
    final playlists = showLibrary
        ? ref.watch(playlistsProvider).valueOrNull ?? const []
        : const [];

    Widget item({
      required Widget leading,
      required String label,
      required VoidCallback onTap,
      bool active = false,
    }) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            SizedBox.square(dimension: 26, child: Center(child: leading)),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? AppColors.text : AppColors.textMuted,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Container(
      width: 240,
      color: AppColors.sidebar,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 24, 12, 20),
              child: Row(
                children: [
                  const ClipOval(
                    child: Image(
                      image: AssetImage('assets/images/logo_round.png'),
                      width: 36,
                      height: 36,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Beatify',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
            ),
            for (final (i, d) in dests.indexed)
              item(
                leading: Icon(
                  i == selected ? d.selected : d.icon,
                  color: i == selected ? AppColors.text : AppColors.textMuted,
                ),
                label: d.label,
                active: i == selected,
                onTap: () => onSelect(i),
              ),
            if (showLibrary) ...[
              const SizedBox(height: 24),
              item(
                leading: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: AppColors.textMuted,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: const Icon(
                    Icons.add_rounded,
                    size: 20,
                    color: AppColors.sidebar,
                  ),
                ),
                label: 'Buat Playlist',
                onTap: () async {
                  final p = await createPlaylist(context, ref, open: false);
                  if (p != null) push(PlaylistDetailPage(playlistId: p.id));
                },
              ),
              item(
                leading: const LikedCover(size: 24, radius: 3),
                label: 'Lagu Disukai',
                onTap: () => push(const LikedSongsPage()),
              ),
              const Divider(height: 24, indent: 12, endIndent: 12),
              Expanded(
                child: ListView(
                  children: [
                    for (final p in playlists)
                      InkWell(
                        onTap: () => push(PlaylistDetailPage(playlistId: p.id)),
                        borderRadius: BorderRadius.circular(6),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          child: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppColors.textMuted),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ] else
              const Spacer(),
          ],
        ),
      ),
    );
  }
}

/// Jumlah album yang tampil di Home; sisanya di halaman Semua album.
const _homeAlbums = 12;

class _HomeContent extends ConsumerWidget {
  const _HomeContent();

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 11) return 'Selamat pagi';
    if (hour < 15) return 'Selamat siang';
    if (hour < 18) return 'Selamat sore';
    return 'Selamat malam';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(songsPageProvider(''));
    final albums = ref.watch(albumsPageProvider(''));
    final user = ref.watch(authStateProvider).value;
    final isAdmin = user?.role == 'admin';
    final canUpload = isAdmin || user?.isVerified == true;
    final width = MediaQuery.sizeOf(context).width;
    final showAdmin = isAdmin && width < Breakpoints.rail;
    final pad = width >= Breakpoints.tablet ? 32.0 : 16.0;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(homeFeedProvider);
        ref.invalidate(playlistsProvider);
        refreshCatalog(ref.invalidate);
      },
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(pad, 24, pad, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _greeting(),
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          if (user != null)
                            Text(
                              'Hai ${user.username}, mau dengar apa hari ini?',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    if (showAdmin)
                      IconButton(
                        tooltip: 'Users',
                        icon: const Icon(Icons.group_outlined),
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const AdminDashboardPage(),
                          ),
                        ),
                      ),
                    if (canUpload) ...[
                      const SizedBox(width: 8),
                      width >= Breakpoints.tablet
                          ? FilledButton.icon(
                              onPressed: () => _openUpload(context),
                              icon: const Icon(Icons.upload_rounded),
                              label: const Text('Upload'),
                            )
                          : IconButton.filled(
                              tooltip: 'Upload lagu',
                              onPressed: () => _openUpload(context),
                              icon: const Icon(Icons.upload_rounded),
                            ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, 16, pad, 0),
            sliver: const _QuickAccess(),
          ),
          ...?ref
              .watch(homeFeedProvider)
              .whenOrNull(
                data: (feed) => [
                  if (feed.stats.totalPlays > 0)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(pad, 16, pad, 0),
                      sliver: SliverToBoxAdapter(
                        child: _StatsCard(stats: feed.stats),
                      ),
                    ),
                  for (final section in feed.sections) ...[
                    _SectionHeader(title: section.title, pad: pad),
                    SliverToBoxAdapter(
                      child: _SongCarousel(songs: section.songs, pad: pad),
                    ),
                  ],
                ],
              ),
          if (albums.items.isNotEmpty) ...[
            _SectionHeader(
              title: 'Album',
              pad: pad,
              trailing: albums.items.length > _homeAlbums || albums.hasMore
                  ? TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const AlbumsPage()),
                      ),
                      child: const Text('Lihat semua'),
                    )
                  : null,
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: pad),
              sliver: SliverGrid(
                gridDelegate: albumGridDelegate,
                delegate: SliverChildBuilderDelegate(
                  (_, i) => AlbumCard(album: albums.items[i]),
                  childCount: albums.items.length.clamp(0, _homeAlbums),
                ),
              ),
            ),
          ],
          if (songs.items.isNotEmpty)
            _SectionHeader(
              title: 'Semua lagu',
              pad: pad,
              trailing: TextButton.icon(
                onPressed: () => ref
                    .read(audioPlayerControllerProvider)
                    .playQueue(
                      songs.items,
                      Random().nextInt(songs.items.length),
                    ),
                icon: const Icon(Icons.shuffle_rounded, size: 18),
                label: const Text('Acak'),
              ),
            ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: pad - 8),
            sliver: PagedSliver(
              state: songs,
              onLoadMore: () =>
                  ref.read(songsPageProvider('').notifier).loadMore(),
              itemBuilder: (_, _, song) =>
                  SongTile(song: song, queue: songs.items),
              empty: _EmptyState(
                icon: Icons.library_music_outlined,
                title: 'Belum ada lagu',
                message: canUpload
                    ? 'Upload lagu atau satu album sekaligus.'
                    : 'Lagu yang diunggah akan muncul di sini.',
                action: canUpload
                    ? FilledButton.icon(
                        onPressed: () => _openUpload(context),
                        icon: const Icon(Icons.upload_rounded),
                        label: const Text('Upload lagu'),
                      )
                    : null,
              ),
            ),
          ),
          const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
        ],
      ),
    );
  }

  void _openUpload(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const UploadSongPage()));
}

/// Akses cepat ala "Selamat siang": Lagu Disukai + playlist terbaru.
class _QuickAccess extends ConsumerWidget {
  const _QuickAccess();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final liked = ref.watch(likedSongsProvider).valueOrNull ?? const [];
    final playlists = ref.watch(playlistsProvider).valueOrNull ?? const [];
    final shown = playlists.reversed.take(5).toList();
    void push(Widget page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

    final tiles = <Widget>[
      _QuickTile(
        cover: const LikedCover(radius: 0),
        title: 'Lagu Disukai',
        songs: liked,
        onTap: () => push(const LikedSongsPage()),
      ),
      for (final p in shown)
        _QuickTile(
          cover: PlaylistCover(playlist: p, radius: 0),
          title: p.name,
          songs: p.songs,
          onTap: () => openPlaylist(context, p.id),
        ),
      if (shown.length < 5)
        _QuickTile(
          cover: Container(
            color: AppColors.surfaceHigh,
            child: const Icon(Icons.add_rounded, color: AppColors.text),
          ),
          title: 'Buat playlist',
          songs: const [],
          onTap: () => createPlaylist(context, ref),
        ),
    ];
    final wide = width >= Breakpoints.rail;
    return SliverGrid.count(
      crossAxisCount: width >= 1200 ? 3 : 2,
      mainAxisSpacing: wide ? 16 : 8,
      crossAxisSpacing: wide ? 16 : 8,
      childAspectRatio: wide ? 5 : 3.2,
      children: tiles,
    );
  }
}

class _QuickTile extends ConsumerStatefulWidget {
  const _QuickTile({
    required this.cover,
    required this.title,
    required this.songs,
    required this.onTap,
  });
  final Widget cover;
  final String title;
  final List<SongEntity> songs;
  final VoidCallback onTap;

  @override
  ConsumerState<_QuickTile> createState() => _QuickTileState();
}

class _QuickTileState extends ConsumerState<_QuickTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _hover ? AppColors.surfaceHigh : AppColors.surface,
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        onHover: (h) => setState(() => _hover = h),
        child: Row(
          children: [
            AspectRatio(aspectRatio: 1, child: widget.cover),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (_hover && widget.songs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: IconButton.filled(
                  tooltip: 'Putar',
                  onPressed: () => ref
                      .read(audioPlayerControllerProvider)
                      .playQueue(widget.songs, 0),
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
              )
            else
              const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.pad, this.trailing});
  final String title;
  final double pad;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(pad, 24, pad - 8, 12),
      sliver: SliverToBoxAdapter(
        child: Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// Statistik dengar user: total putar, waktu dengar, artis & genre favorit.
class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.stats});
  final ListeningStats stats;

  @override
  Widget build(BuildContext context) {
    final minutes = (stats.totalSeconds / 60).round();
    Widget figure(IconData icon, String value, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: AppColors.accent, size: 28),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: const TextStyle(
                color: AppColors.text,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ],
    );
    Widget chips(String label, List<NamedCount> items) => Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        for (final n in items.take(3))
          Chip(
            visualDensity: VisualDensity.compact,
            label: Text('${n.name} · ${n.plays}×'),
          ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.accent.withValues(alpha: 0.16), AppColors.surface],
        ),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Statistik dengarmu',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 32,
            runSpacing: 16,
            children: [
              figure(
                Icons.play_circle_outline_rounded,
                '${stats.totalPlays}',
                'kali diputar',
              ),
              figure(Icons.timer_outlined, '$minutes', 'menit didengar'),
            ],
          ),
          if (stats.topArtists.isNotEmpty) ...[
            const SizedBox(height: 16),
            chips('Artis favorit', stats.topArtists),
          ],
          if (stats.topGenres.isNotEmpty) ...[
            const SizedBox(height: 8),
            chips('Genre favorit', stats.topGenres),
          ],
        ],
      ),
    );
  }
}

/// Deretan lagu horizontal (bisa digeser dengan sentuh maupun mouse).
class _SongCarousel extends ConsumerWidget {
  const _SongCarousel({required this.songs, required this.pad});
  final List<SongEntity> songs;
  final double pad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentId = ref.watch(currentSongProvider)?.id;
    return SizedBox(
      height: 214,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(
          context,
        ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: pad),
          itemCount: songs.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, i) {
            final song = songs[i];
            final playing = song.id == currentId;
            return SizedBox(
              width: 150,
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  hoverColor: AppColors.surfaceHigh,
                  onTap: () => ref
                      .read(audioPlayerControllerProvider)
                      .playQueue(songs, i),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SongCover(
                          url: song.coverImageUrl,
                          size: 138,
                          radius: 10,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: playing ? AppColors.accent : AppColors.text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 40, color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

class _OfflineBanner extends ConsumerWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      color: AppColors.warning.withValues(alpha: 0.12),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                color: AppColors.warning,
                size: 18,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Mode offline — hanya musik lokal yang tersedia',
                  style: TextStyle(color: AppColors.warning, fontSize: 13),
                ),
              ),
              TextButton(
                onPressed: () =>
                    ref.read(authStateProvider.notifier).retryConnection(),
                child: const Text('Sambung ulang'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
