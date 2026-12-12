import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import '../../domain/entities/song_entity.dart';
import '../providers/music_providers.dart';
import '../pages/player_page.dart';
import '../../../../core/theme/app_theme.dart';
import 'playlist_widgets.dart';
import 'song_cover.dart';

/// Bar pemutar bawah. HP: ringkas (cover, judul, play, next). Layar lebar: kontrol
/// lengkap + seek bar di tengah, seperti pemutar desktop.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(currentSongProvider);
    if (song == null) return const SizedBox.shrink();
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.desktop;
    void open() => Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const PlayerPage()));

    return Material(
      color: AppColors.sidebar,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: wide
              ? _WideBar(song: song, onOpen: open)
              : _CompactBar(song: song, onOpen: open),
        ),
      ),
    );
  }
}

class _SongInfo extends StatelessWidget {
  const _SongInfo({required this.song, required this.onOpen, this.cover = 44});
  final SongEntity song;
  final VoidCallback onOpen;
  final double cover;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            SongCover(
              url: song.coverImageUrl,
              path: song.coverImagePath,
              size: cover,
              radius: 6,
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.text,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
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
          ],
        ),
      ),
    );
  }
}

class _PlayButton extends ConsumerWidget {
  const _PlayButton({this.size = 40});
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(isPlayingProvider);
    final c = ref.read(audioPlayerControllerProvider);
    return IconButton.filled(
      tooltip: playing ? 'Jeda' : 'Putar',
      style: IconButton.styleFrom(
        backgroundColor: AppColors.text,
        foregroundColor: AppColors.background,
        fixedSize: Size.square(size),
        minimumSize: Size.square(size),
      ),
      onPressed: () => playing ? c.pause() : c.resume(),
      icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
    );
  }
}

class _CompactBar extends ConsumerWidget {
  const _CompactBar({required this.song, required this.onOpen});
  final SongEntity song;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        StreamBuilder<Duration>(
          stream: player.positionStream,
          builder: (context, snap) {
            final total = player.duration?.inMilliseconds ?? 0;
            final pos = snap.data?.inMilliseconds ?? 0;
            return LinearProgressIndicator(
              value: total > 0 ? (pos / total).clamp(0.0, 1.0) : 0,
              minHeight: 2,
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: _SongInfo(song: song, onOpen: onOpen),
              ),
              LikeButton(song: song),
              const _PlayButton(),
              IconButton(
                tooltip: 'Berikutnya',
                icon: const Icon(Icons.skip_next_rounded),
                onPressed: () =>
                    ref.read(audioPlayerControllerProvider).skipNext(),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WideBar extends ConsumerWidget {
  const _WideBar({required this.song, required this.onOpen});
  final SongEntity song;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.read(audioPlayerControllerProvider);
    final shuffle = ref.watch(shuffleModeProvider);
    final repeat = ref.watch(repeatModeProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: _SongInfo(song: song, onOpen: onOpen, cover: 52),
                  ),
                  LikeButton(song: song, size: 20),
                ],
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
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
                      icon: const Icon(Icons.skip_previous_rounded),
                      onPressed: c.skipPrevious,
                    ),
                    const SizedBox(width: 4),
                    const _PlayButton(size: 40),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Berikutnya',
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
                const SeekBar(compact: true),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Align(
              alignment: Alignment.centerRight,
              heightFactor: 1,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!song.isLocal)
                    IconButton(
                      tooltip: 'Tambah ke playlist',
                      icon: const Icon(Icons.playlist_add_rounded, size: 22),
                      onPressed: () =>
                          showAddToPlaylistSheet(context, ref, song),
                    ),
                  const VolumeBar(width: 100),
                  IconButton(
                    tooltip: 'Buka pemutar',
                    icon: const Icon(Icons.open_in_full_rounded, size: 20),
                    onPressed: onOpen,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _fmt(Duration d) =>
    '${d.inMinutes}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

/// Slider posisi lagu + waktu. [compact]: waktu di kiri/kanan slider (satu baris).
class SeekBar extends ConsumerWidget {
  const SeekBar({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerProvider);
    return StreamBuilder<Duration>(
      stream: player.positionStream,
      builder: (context, snap) {
        final pos = snap.data ?? Duration.zero;
        final total = player.duration ?? Duration.zero;
        final value = total.inMilliseconds > 0
            ? (pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0)
            : 0.0;
        const timeStyle = TextStyle(
          fontSize: 12,
          color: AppColors.textMuted,
          fontFeatures: [FontFeature.tabularFigures()],
        );
        final slider = SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: compact ? 3 : 4,
            thumbShape: RoundSliderThumbShape(
              enabledThumbRadius: compact ? 5 : 7,
            ),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: value,
            semanticFormatterCallback: (_) =>
                '${_fmt(pos)} dari ${_fmt(total)}',
            onChanged: total == Duration.zero
                ? null
                : (v) => player.seek(
                    Duration(milliseconds: (v * total.inMilliseconds).toInt()),
                  ),
          ),
        );
        if (compact) {
          return Row(
            children: [
              Text(_fmt(pos), style: timeStyle),
              Expanded(child: SizedBox(height: 28, child: slider)),
              Text(_fmt(total), style: timeStyle),
            ],
          );
        }
        return Column(
          children: [
            slider,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_fmt(pos), style: timeStyle),
                  Text(_fmt(total), style: timeStyle),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Ikon bisu + slider volume player.
class VolumeBar extends ConsumerWidget {
  const VolumeBar({super.key, this.width = 120});
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerProvider);
    return StreamBuilder<double>(
      stream: player.volumeStream,
      builder: (context, snap) {
        final volume = snap.data ?? player.volume;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: volume == 0 ? 'Bunyikan' : 'Bisukan',
              icon: Icon(
                volume == 0
                    ? Icons.volume_off_rounded
                    : volume < 0.5
                    ? Icons.volume_down_rounded
                    : Icons.volume_up_rounded,
                size: 20,
              ),
              onPressed: () => player.setVolume(volume == 0 ? 1 : 0),
            ),
            SizedBox(
              width: width,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 14,
                  ),
                ),
                child: Slider(
                  value: volume.clamp(0.0, 1.0),
                  semanticFormatterCallback: (v) =>
                      'Volume ${(v * 100).round()}%',
                  onChanged: player.setVolume,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
