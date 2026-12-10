import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/album_entity.dart';
import '../providers/music_providers.dart';
import '../widgets/media_card.dart';
import '../widgets/song_cover.dart';
import '../widgets/song_tile.dart';
import 'artist_page.dart';

class AlbumPage extends ConsumerWidget {
  const AlbumPage({super.key, required this.album, this.highlightSongId});
  final AlbumEntity album;

  /// Lagu yang disorot & digulir ke tengah (dibuka dari kartu lagu).
  final String? highlightSongId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.tablet;
    final controller = ref.read(audioPlayerControllerProvider);
    final songsAsync = ref.watch(albumSongsProvider(album.name));
    final songs = songsAsync.valueOrNull ?? const [];
    // Album yang dibuka dari kartu lagu belum punya ringkasan: hitung dari lagunya.
    final count = songs.isEmpty ? album.songCount : songs.length;
    final seconds = songs.isEmpty
        ? album.totalSeconds
        : songs.fold(0, (sum, s) => sum + s.duration);
    final minutes = (seconds / 60).round();
    final artists = {for (final s in songs) s.artist.trim()};
    final artist = artists.length > 1 ? 'Various Artists' : album.artist;
    final canOpenArtist = artist != 'Various Artists';

    final info = Column(
      crossAxisAlignment: wide
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        const Text(
          'ALBUM',
          style: TextStyle(
            color: AppColors.accent,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.6,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          album.name,
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            InkWell(
              onTap: canOpenArtist
                  ? () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ArtistPage(name: artist),
                      ),
                    )
                  : null,
              child: Text(
                artist,
                style: const TextStyle(
                  color: AppColors.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              ' · $count lagu · $minutes menit',
              style: const TextStyle(color: AppColors.textMuted),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: songs.isEmpty
                  ? null
                  : () => controller.playQueue(songs, 0),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Putar'),
            ),
            OutlinedButton.icon(
              onPressed: songs.isEmpty
                  ? null
                  : () {
                      if (!ref.read(shuffleModeProvider)) {
                        controller.toggleShuffle();
                      }
                      controller.playQueue(
                        songs,
                        Random().nextInt(songs.length),
                      );
                    },
              icon: const Icon(Icons.shuffle_rounded),
              label: const Text('Acak'),
            ),
          ],
        ),
      ],
    );

    final cover = SongCover(
      url: album.coverImageUrl,
      size: wide ? 220 : 200,
      radius: 16,
      icon: Icons.album_rounded,
    );

    return Scaffold(
      appBar: AppBar(),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  cover,
                  const SizedBox(width: 28),
                  Expanded(child: info),
                ],
              )
            else ...[
              Center(child: cover),
              const SizedBox(height: 20),
              info,
            ],
            const SizedBox(height: 28),
            ...songsAsync.when(
              data: (songs) => [
                SongColumn(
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
              ],
              loading: () => const [
                Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
              error: (_, _) => [
                Center(
                  child: TextButton.icon(
                    onPressed: () =>
                        ref.invalidate(albumSongsProvider(album.name)),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Gagal memuat lagu. Coba lagi'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
