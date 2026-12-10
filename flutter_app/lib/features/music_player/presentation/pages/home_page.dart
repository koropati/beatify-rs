import 'dart:math';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/music_providers.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../widgets/mini_player.dart';
import '../widgets/song_cover.dart';
import '../widgets/song_tile.dart';
import 'album_page.dart';
import 'library_page.dart';
import 'playlists_page.dart';
import 'upload_song_page.dart';
import '../../../reading_book/presentation/pages/reading_book_page.dart';
import '../../../admin/presentation/pages/admin_dashboard_page.dart';
import '../../../auth/presentation/pages/profile_page.dart';
import '../../domain/entities/album_entity.dart';
import '../../domain/entities/home_feed_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../../../../core/widgets/max_width.dart';
import '../../../../core/theme/app_theme.dart';

typedef _Dest = ({IconData icon, IconData selected, String label, Widget page});

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  String _selected = 'Home';

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).value;
    final isOffline = ref.watch(isOfflineModeProvider);
    final isAdmin = user?.role == 'admin';
    final canUpload = (isAdmin || user?.isVerified == true) && !isOffline;
    final showAdmin = isAdmin && !isOffline;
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

    // Bottom nav maksimal 5 item: di HP, Users dibuka dari tombol di header Home.
    final List<_Dest> dests = [
      if (!isOffline)
        (
          icon: Icons.home_outlined,
          selected: Icons.home_rounded,
          label: 'Home',
          page: _HomeContent(
            canUpload: canUpload,
            showAdmin: showAdmin && !wide,
          ),
        ),
      (
        icon: Icons.library_music_outlined,
        selected: Icons.library_music_rounded,
        label: 'Library',
        page: const LibraryPage(),
      ),
      (
        icon: Icons.queue_music_outlined,
        selected: Icons.queue_music_rounded,
        label: 'Playlist',
        page: const PlaylistsPage(),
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
      if (!isOffline)
        (
          icon: Icons.person_outline_rounded,
          selected: Icons.person_rounded,
          label: 'Profil',
          page: const ProfilePage(),
        ),
    ];
    var index = dests.indexWhere((d) => d.label == _selected);
    // Tab yang hilang (mis. masuk mode offline) → jatuh ke Library.
    if (index < 0) {
      index = max(0, dests.indexWhere((d) => d.label == 'Library'));
    }
    void select(int i) {
      // Kembali ke Home → muat ulang rekomendasi dari riwayat putar terbaru.
      if (dests[i].label == 'Home') ref.invalidate(homeFeedProvider);
      setState(() => _selected = dests[i].label);
    }

    final content = Column(
      children: [
        if (isOffline) const _OfflineBanner(),
        Expanded(
          child: wide
              ? MaxWidth(width: 1280, child: dests[index].page)
              : dests[index].page,
        ),
        const MiniPlayer(),
      ],
    );

    final extended = width >= 1200;
    return Scaffold(
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  extended: extended,
                  minExtendedWidth: 220,
                  selectedIndex: index,
                  onDestinationSelected: select,
                  labelType: extended
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  leading: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 20, 8, 24),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const ClipOval(
                          child: Image(
                            image: AssetImage('assets/images/logo_round.png'),
                            width: 40,
                            height: 40,
                          ),
                        ),
                        if (extended) ...[
                          const SizedBox(width: 12),
                          Text(
                            'Beatify',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ],
                      ],
                    ),
                  ),
                  destinations: [
                    for (final d in dests)
                      NavigationRailDestination(
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.selected),
                        label: Text(d.label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: content),
              ],
            )
          : content,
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

class _HomeContent extends ConsumerWidget {
  const _HomeContent({required this.canUpload, required this.showAdmin});
  final bool canUpload;
  final bool showAdmin;

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 11) return 'Selamat pagi';
    if (hour < 15) return 'Selamat siang';
    if (hour < 18) return 'Selamat sore';
    return 'Selamat malam';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songsAsync = ref.watch(onlineSongsProvider);
    final albums = ref.watch(albumsProvider);
    final user = ref.watch(authStateProvider).value;
    final width = MediaQuery.sizeOf(context).width;
    final pad = width >= Breakpoints.tablet ? 32.0 : 16.0;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(homeFeedProvider);
        ref.invalidate(onlineSongsProvider);
        await ref.read(onlineSongsProvider.future);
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
          ...songsAsync.when(
            data: (songs) => songs.isEmpty
                ? [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _EmptyState(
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
                  ]
                : [
                    if (albums.isNotEmpty) ...[
                      _SectionHeader(title: 'Album', pad: pad),
                      SliverPadding(
                        padding: EdgeInsets.symmetric(horizontal: pad),
                        sliver: SliverGrid(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 200,
                                mainAxisSpacing: 16,
                                crossAxisSpacing: 16,
                                childAspectRatio: 0.74,
                              ),
                          delegate: SliverChildBuilderDelegate(
                            (_, i) => _AlbumCard(album: albums[i]),
                            childCount: albums.length,
                          ),
                        ),
                      ),
                    ],
                    _SectionHeader(
                      title: 'Semua lagu',
                      pad: pad,
                      trailing: TextButton.icon(
                        onPressed: () => ref
                            .read(audioPlayerControllerProvider)
                            .playQueue(songs, Random().nextInt(songs.length)),
                        icon: const Icon(Icons.shuffle_rounded, size: 18),
                        label: const Text('Acak'),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: pad - 8),
                      sliver: SliverList.builder(
                        itemCount: songs.length,
                        itemBuilder: (_, i) =>
                            SongTile(song: songs[i], queue: songs),
                      ),
                    ),
                  ],
            loading: () => const [
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            error: (e, _) => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyState(
                  icon: Icons.wifi_off_rounded,
                  title: 'Gagal memuat lagu',
                  message: 'Periksa koneksi lalu coba lagi.',
                  action: OutlinedButton.icon(
                    onPressed: () => ref.invalidate(onlineSongsProvider),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Coba lagi'),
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

  void _openUpload(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const UploadSongPage()));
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

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({required this.album});
  final AlbumEntity album;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        hoverColor: AppColors.surfaceHigh,
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => AlbumPage(album: album))),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: SongCover(
                  url: album.coverImageUrl,
                  radius: 10,
                  icon: Icons.album_rounded,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                album.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${album.artist} · ${album.songs.length} lagu',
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
