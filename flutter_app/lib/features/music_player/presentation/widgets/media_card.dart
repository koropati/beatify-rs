import 'package:dartz/dartz.dart' show Either;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/album_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../pages/album_page.dart';
import '../pages/artist_page.dart';
import '../providers/music_providers.dart';

/// Kartu album/lagu/artis ala Spotify: klik kartu membuka detail; saat kursor
/// di atas kartu muncul tombol play hijau yang langsung memutar.
class MediaCard extends StatefulWidget {
  const MediaCard({
    super.key,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onOpen,
    this.onPlay,
    this.circle = false,
    this.active = false,
  });

  final Widget cover;
  final String title;
  final String subtitle;
  final VoidCallback onOpen;
  final VoidCallback? onPlay;

  /// Cover bulat (artis).
  final bool circle;

  /// Judul berwarna aksen (mis. lagu yang sedang diputar).
  final bool active;

  @override
  State<MediaCard> createState() => _MediaCardState();
}

class _MediaCardState extends State<MediaCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final showPlay = _hover && widget.onPlay != null;
    return Material(
      color: _hover ? AppColors.surfaceHigh : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        hoverColor: Colors.transparent,
        onTap: widget.onOpen,
        onHover: (h) => setState(() => _hover = h),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    widget.circle
                        ? ClipOval(child: widget.cover)
                        : widget.cover,
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: IgnorePointer(
                        ignoring: !showPlay,
                        child: AnimatedSlide(
                          offset: showPlay ? Offset.zero : const Offset(0, .3),
                          duration: const Duration(milliseconds: 180),
                          child: AnimatedOpacity(
                            opacity: showPlay ? 1 : 0,
                            duration: const Duration(milliseconds: 180),
                            child: DecoratedBox(
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black54,
                                    blurRadius: 12,
                                    offset: Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: IconButton.filled(
                                tooltip: 'Putar',
                                iconSize: 28,
                                style: IconButton.styleFrom(
                                  fixedSize: const Size.square(48),
                                ),
                                onPressed: widget.onPlay,
                                icon: const Icon(Icons.play_arrow_rounded),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.active ? AppColors.accent : AppColors.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.subtitle,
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

/// Muat daftar lagu lalu putar dari awal (tombol play album/artis).
Future<void> playLoaded(
  WidgetRef ref,
  Future<Either<Exception, List<SongEntity>>> load,
) async {
  final result = await load;
  result.fold(
    (_) => ref.read(playbackErrorProvider.notifier).state =
        'Gagal memuat lagu. Periksa koneksi internet.',
    (songs) => ref.read(audioPlayerControllerProvider).playQueue(songs, 0),
  );
}

/// Buka album dari [song] dengan lagu itu disorot; lagu tanpa album → halaman artis.
void openSongAlbum(BuildContext context, SongEntity song) {
  final album = song.album?.trim() ?? '';
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => album.isEmpty
          ? ArtistPage(name: song.artist, highlightSongId: song.id)
          : AlbumPage(
              album: AlbumEntity(
                name: album,
                artist: song.artist,
                coverImageUrl: song.coverImageUrl,
                songCount: 0,
                totalSeconds: 0,
              ),
              highlightSongId: song.id,
            ),
    ),
  );
}

/// Kolom lagu (bukan lazy, agar lagu yang disorot bisa digulir ke tengah layar).
class SongColumn extends StatefulWidget {
  const SongColumn({
    super.key,
    required this.songs,
    required this.tileBuilder,
    this.highlightSongId,
  });

  final List<SongEntity> songs;
  final String? highlightSongId;

  /// Bangun tile ke-i; [key] wajib dipasang dan [highlighted] menandai sorotan.
  final Widget Function(int i, Key? key, bool highlighted) tileBuilder;

  @override
  State<SongColumn> createState() => _SongColumnState();
}

class _SongColumnState extends State<SongColumn> {
  final _target = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.highlightSongId == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _target.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.4,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final (i, s) in widget.songs.indexed)
          widget.tileBuilder(
            i,
            s.id == widget.highlightSongId ? _target : null,
            s.id == widget.highlightSongId,
          ),
      ],
    );
  }
}
