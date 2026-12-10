import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/album_entity.dart';
import '../pages/album_page.dart';
import 'song_cover.dart';

/// Grid untuk kartu album (dipakai Home, Semua Album, Cari).
const albumGridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 200,
  mainAxisSpacing: 16,
  crossAxisSpacing: 16,
  childAspectRatio: 0.74,
);

class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album});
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
                '${album.artist} · ${album.songCount} lagu',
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
