import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/album_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../providers/music_providers.dart';
import '../widgets/album_card.dart';
import '../widgets/media_card.dart';
import '../widgets/song_cover.dart';
import '../widgets/song_tile.dart';

/// Album yang muncul di lagu-lagu [songs] (urut kemunculan).
List<AlbumEntity> albumsOf(List<SongEntity> songs) {
  final byName = <String, List<SongEntity>>{};
  for (final s in songs) {
    final name = s.album?.trim() ?? '';
    if (name.isNotEmpty) byName.putIfAbsent(name, () => []).add(s);
  }
  return [
    for (final e in byName.entries)
      AlbumEntity(
        name: e.key,
        artist: e.value.first.artist,
        coverImageUrl: e.value
            .map((s) => s.coverImageUrl)
            .whereType<String>()
            .firstOrNull,
        songCount: e.value.length,
        totalSeconds: e.value.fold(0, (sum, s) => sum + s.duration),
      ),
  ];
}

/// Detail artis: lagu terpopuler dan albumnya.
class ArtistPage extends ConsumerWidget {
  const ArtistPage({
    super.key,
    required this.name,
    this.coverUrl,
    this.highlightSongId,
  });

  final String name;
  final String? coverUrl;
  final String? highlightSongId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= Breakpoints.tablet;
    final pad = wide ? 32.0 : 16.0;
    final songsAsync = ref.watch(artistSongsProvider(name));
    final songs = songsAsync.valueOrNull ?? const <SongEntity>[];
    final cover =
        coverUrl ??
        songs.map((s) => s.coverImageUrl).whereType<String>().firstOrNull;
    final player = ref.read(audioPlayerControllerProvider);
    final albums = albumsOf(songs);

    final avatar = DecoratedBox(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 32,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipOval(
        child: SongCover(
          url: cover,
          size: wide ? 200 : (width * 0.5).clamp(140, 220),
          radius: 0,
          icon: Icons.person_rounded,
        ),
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Artis',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.text,
            fontSize: wide ? (width >= Breakpoints.desktop ? 64 : 44) : 30,
            fontWeight: FontWeight.w900,
            letterSpacing: -1,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          songsAsync.hasValue ? '${songs.length} lagu' : '',
          style: const TextStyle(color: AppColors.text),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(name),
        backgroundColor: AppColors.secondary.withValues(alpha: 0.18),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(pad, 16, pad, 20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.secondary.withValues(alpha: 0.18),
                    AppColors.background,
                  ],
                ),
              ),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        avatar,
                        const SizedBox(width: 28),
                        Expanded(child: info),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(child: avatar),
                        const SizedBox(height: 20),
                        info,
                      ],
                    ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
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
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 16, pad, 8),
              child: Text(
                'Populer',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad - 8),
              child: songsAsync.when(
                data: (songs) => SongColumn(
                  songs: songs,
                  highlightSongId: highlightSongId,
                  tileBuilder: (i, key, highlighted) => SongTile(
                    key: key,
                    song: songs[i],
                    queue: songs,
                    index: i,
                    highlighted: highlighted,
                  ),
                ),
                loading: () => const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => Center(
                  child: TextButton.icon(
                    onPressed: () => ref.invalidate(artistSongsProvider(name)),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Gagal memuat lagu. Coba lagi'),
                  ),
                ),
              ),
            ),
            if (albums.isNotEmpty) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 28, pad, 8),
                child: Text(
                  'Album',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              CardRow(
                pad: pad - 10,
                children: [for (final a in albums) AlbumCard(album: a)],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Deretan kartu horizontal (bisa digeser dengan sentuh maupun mouse).
class CardRow extends StatelessWidget {
  const CardRow({
    super.key,
    required this.children,
    required this.pad,
    this.cardWidth = 180,
  });

  final List<Widget> children;
  final double pad;
  final double cardWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      // Cover persegi + padding kartu + dua baris teks.
      height: cardWidth + 56,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(
          context,
        ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: pad),
          children: [
            for (final c in children) SizedBox(width: cardWidth, child: c),
          ],
        ),
      ),
    );
  }
}
