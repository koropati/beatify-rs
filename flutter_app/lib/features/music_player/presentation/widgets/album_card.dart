import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/entities/album_entity.dart';
import '../../domain/entities/artist_entity.dart';
import '../pages/album_page.dart';
import '../pages/artist_page.dart';
import '../providers/music_providers.dart';
import 'media_card.dart';
import 'song_cover.dart';

/// Grid untuk kartu album (dipakai Home, Semua Album, Cari).
const albumGridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 200,
  mainAxisSpacing: 8,
  crossAxisSpacing: 8,
  childAspectRatio: 0.74,
);

class AlbumCard extends ConsumerWidget {
  const AlbumCard({super.key, required this.album});
  final AlbumEntity album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MediaCard(
      cover: SongCover(
        url: album.coverImageUrl,
        radius: 8,
        icon: Icons.album_rounded,
      ),
      title: album.name,
      subtitle: '${album.artist} · ${album.songCount} lagu',
      onOpen: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => AlbumPage(album: album))),
      onPlay: () => playLoaded(
        ref,
        ref.read(musicRepositoryProvider).getAlbumSongs(album.name),
      ),
    );
  }
}

class ArtistCard extends ConsumerWidget {
  const ArtistCard({super.key, required this.artist});
  final ArtistEntity artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MediaCard(
      circle: true,
      cover: SongCover(
        url: artist.coverImageUrl,
        radius: 0,
        icon: Icons.person_rounded,
      ),
      title: artist.name,
      subtitle: 'Artis',
      onOpen: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              ArtistPage(name: artist.name, coverUrl: artist.coverImageUrl),
        ),
      ),
      onPlay: () => playLoaded(
        ref,
        ref.read(musicRepositoryProvider).getArtistSongs(artist.name),
      ),
    );
  }
}
