import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/playlist_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../providers/music_providers.dart';
import 'playlist_widgets.dart';
import 'song_cover.dart';

String formatSeconds(int seconds) {
  if (seconds <= 0) return '–:––';
  final m = seconds ~/ 60, s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Baris lagu responsif: di layar lebar menampilkan kolom album dan durasi.
/// [index] tampil sebagai nomor trek (halaman album) menggantikan cover.
/// [playlist]: tile di halaman playlist (menu mendapat opsi hapus dari playlist).
class SongTile extends ConsumerWidget {
  const SongTile({
    super.key,
    required this.song,
    required this.queue,
    this.index,
    this.playlist,
    this.highlighted = false,
  });

  final SongEntity song;
  final List<SongEntity> queue;
  final int? index;
  final PlaylistEntity? playlist;

  /// Disorot (mis. lagu yang dipilih dari Home saat membuka albumnya).
  final bool highlighted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCurrent = ref.watch(currentSongProvider)?.id == song.id;
    final isPlaying = isCurrent && ref.watch(isPlayingProvider);
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.desktop;
    final titleColor = isCurrent ? AppColors.accent : AppColors.text;

    Widget leading;
    if (index != null) {
      leading = SizedBox(
        width: 32,
        child: Center(
          child: isPlaying
              ? const Icon(
                  Icons.graphic_eq_rounded,
                  color: AppColors.accent,
                  size: 20,
                )
              : Text(
                  '${index! + 1}',
                  style: TextStyle(
                    color: isCurrent ? AppColors.accent : AppColors.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
        ),
      );
    } else {
      leading = Stack(
        children: [
          SongCover(
            url: song.coverImageUrl,
            path: song.coverImagePath,
            size: 48,
            radius: 6,
          ),
          if (isPlaying)
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Icon(
                Icons.graphic_eq_rounded,
                color: AppColors.accent,
              ),
            ),
        ],
      );
    }

    return Semantics(
      button: true,
      label: '${song.title} oleh ${song.artist}',
      child: Material(
        color: isCurrent
            ? AppColors.accent.withValues(alpha: 0.08)
            : highlighted
            ? AppColors.surfaceHigh
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          hoverColor: AppColors.surfaceHigh,
          onTap: () {
            final i = queue.indexWhere((s) => s.id == song.id);
            ref
                .read(audioPlayerControllerProvider)
                .playQueue(queue, i < 0 ? 0 : i);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 14),
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: titleColor,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                if (wide && index == null)
                  Expanded(
                    flex: 3,
                    child: Text(
                      song.album ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 13,
                      ),
                    ),
                  ),
                if (wide) LikeButton(song: song, size: 20),
                const SizedBox(width: 12),
                Text(
                  formatSeconds(song.duration),
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                SongMenuButton(song: song, playlist: playlist),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
