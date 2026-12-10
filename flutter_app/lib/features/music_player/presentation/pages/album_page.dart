import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/max_width.dart';
import '../../domain/entities/album_entity.dart';
import '../providers/music_providers.dart';
import '../widgets/mini_player.dart';
import '../widgets/song_cover.dart';
import '../widgets/song_tile.dart';

class AlbumPage extends ConsumerWidget {
  const AlbumPage({super.key, required this.album});
  final AlbumEntity album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.tablet;
    final minutes = (album.totalSeconds / 60).round();
    final controller = ref.read(audioPlayerControllerProvider);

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
        Text(
          '${album.artist} · ${album.songs.length} lagu · $minutes menit',
          textAlign: wide ? TextAlign.start : TextAlign.center,
          style: const TextStyle(color: AppColors.textMuted),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: () => controller.playQueue(album.songs, 0),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Putar'),
            ),
            OutlinedButton.icon(
              onPressed: () {
                if (!ref.read(shuffleModeProvider)) controller.toggleShuffle();
                controller.playQueue(
                  album.songs,
                  Random().nextInt(album.songs.length),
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
      bottomNavigationBar: const MiniPlayer(),
      body: MaxWidth(
        width: 1000,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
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
            for (final (i, s) in album.songs.indexed)
              SongTile(song: s, queue: album.songs, index: i),
          ],
        ),
      ),
    );
  }
}
