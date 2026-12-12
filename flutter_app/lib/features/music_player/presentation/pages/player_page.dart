import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../providers/music_providers.dart';
import '../widgets/mini_player.dart' show SeekBar, VolumeBar;
import '../widgets/playlist_widgets.dart';
import '../widgets/song_cover.dart';
import '../../../../core/theme/app_theme.dart';

class PlayerPage extends ConsumerWidget {
  const PlayerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(currentSongProvider);
    final isPlaying = ref.watch(isPlayingProvider);
    final shuffle = ref.watch(shuffleModeProvider);
    final repeat = ref.watch(repeatModeProvider);
    final c = ref.read(audioPlayerControllerProvider);

    final appBar = AppBar(
      backgroundColor: Colors.transparent,
      leading: IconButton(
        tooltip: 'Tutup',
        icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
        onPressed: () => Navigator.of(context).pop(),
      ),
      centerTitle: true,
      title: Text(
        song?.album?.isNotEmpty == true ? song!.album! : 'SEDANG DIPUTAR',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppColors.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.5,
        ),
      ),
    );

    if (song == null) {
      return Scaffold(
        appBar: appBar,
        body: const Center(child: Text('Tidak ada lagu yang diputar')),
      );
    }

    final art = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.accent.withValues(alpha: 0.18),
            blurRadius: 60,
            offset: const Offset(0, 20),
          ),
        ],
      ),
      child: AspectRatio(
        aspectRatio: 1,
        child: SongCover(
          url: song.coverImageUrl,
          path: song.coverImagePath,
          radius: 20,
        ),
      ),
    );

    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 24, right: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ],
                ),
              ),
              LikeButton(song: song, size: 28),
              SongMenuButton(song: song),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SeekBar(),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            IconButton(
              tooltip: 'Acak',
              isSelected: shuffle,
              color: AppColors.textMuted,
              selectedIcon: const Icon(
                Icons.shuffle_rounded,
                color: AppColors.accent,
              ),
              icon: const Icon(Icons.shuffle_rounded),
              onPressed: c.toggleShuffle,
            ),
            IconButton(
              tooltip: 'Sebelumnya',
              iconSize: 40,
              icon: const Icon(Icons.skip_previous_rounded),
              onPressed: c.skipPrevious,
            ),
            IconButton.filled(
              tooltip: isPlaying ? 'Jeda' : 'Putar',
              iconSize: 40,
              style: IconButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.onAccent,
                fixedSize: const Size.square(72),
              ),
              icon: Icon(
                isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              ),
              onPressed: () => isPlaying ? c.pause() : c.resume(),
            ),
            IconButton(
              tooltip: 'Berikutnya',
              iconSize: 40,
              icon: const Icon(Icons.skip_next_rounded),
              onPressed: c.skipNext,
            ),
            IconButton(
              tooltip: 'Ulangi',
              isSelected: repeat != LoopMode.off,
              color: AppColors.textMuted,
              selectedIcon: Icon(
                repeat == LoopMode.one
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                color: AppColors.accent,
              ),
              icon: const Icon(Icons.repeat_rounded),
              onPressed: c.toggleRepeat,
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Center(child: VolumeBar(width: 200)),
      ],
    );

    return Scaffold(
      appBar: appBar,
      extendBodyBehindAppBar: true,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.surfaceHigh, AppColors.background],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              // Landscape / layar lebar: cover kiri, kontrol kanan.
              if (box.maxWidth >= Breakpoints.rail ||
                  box.maxWidth > box.maxHeight * 1.2) {
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1000),
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Row(
                        children: [
                          Flexible(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: 440,
                                maxHeight: box.maxHeight - 64,
                              ),
                              child: art,
                            ),
                          ),
                          const SizedBox(width: 40),
                          Expanded(child: controls),
                        ],
                      ),
                    ),
                  ),
                );
              }
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(32, 64, 32, 24),
                          child: Center(child: art),
                        ),
                      ),
                      controls,
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
