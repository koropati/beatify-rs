import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/entities/playlist_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../pages/playlist_detail_page.dart';
import '../providers/playlist_providers.dart';
import 'song_cover.dart';

/// Gradasi khas "Lagu Disukai".
const likedGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF4338CA), Color(0xFF818CF8)],
);

void showSnack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Sampul "Lagu Disukai": gradasi ungu dengan ikon hati.
class LikedCover extends StatelessWidget {
  const LikedCover({super.key, this.size, this.radius = 6});
  final double? size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: likedGradient,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: LayoutBuilder(
          builder: (_, c) => Icon(
            Icons.favorite_rounded,
            color: Colors.white,
            size: (c.biggest.shortestSide * 0.42).clamp(12, 96),
          ),
        ),
      ),
    );
  }
}

/// Sampul playlist: mosaik 2×2 dari cover lagu, satu cover, atau ikon.
class PlaylistCover extends StatelessWidget {
  const PlaylistCover({
    super.key,
    required this.playlist,
    this.size,
    this.radius = 6,
  });
  final PlaylistEntity playlist;
  final double? size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final urls = playlist.coverUrls;
    if (urls.length < 4) {
      return SongCover(
        url: urls.firstOrNull,
        size: size,
        radius: radius,
        icon: Icons.queue_music_rounded,
      );
    }
    Widget cell(String url) => Expanded(child: SongCover(url: url, radius: 0));
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Column(
          children: [
            Expanded(child: Row(children: [cell(urls[0]), cell(urls[1])])),
            Expanded(child: Row(children: [cell(urls[2]), cell(urls[3])])),
          ],
        ),
      ),
    );
  }
}

/// Tombol hati suka/batal suka. Lagu lokal (bukan dari server) tidak bisa disukai.
class LikeButton extends ConsumerWidget {
  const LikeButton({super.key, required this.song, this.size = 22});
  final SongEntity song;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (song.isLocal) return const SizedBox.shrink();
    final liked = ref.watch(likedIdsProvider).contains(song.id);
    return IconButton(
      tooltip: liked ? 'Hapus dari Lagu Disukai' : 'Simpan ke Lagu Disukai',
      iconSize: size,
      icon: Icon(
        liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        color: liked ? AppColors.accent : AppColors.textMuted,
      ),
      onPressed: () => toggleLike(context, ref, song),
    );
  }
}

Future<void> toggleLike(
  BuildContext context,
  WidgetRef ref,
  SongEntity song,
) async {
  final result = await ref.read(likedSongsProvider.notifier).toggle(song);
  if (!context.mounted) return;
  showSnack(
    context,
    result.fold(
      (e) => errorMessage(e),
      (liked) =>
          liked ? 'Ditambahkan ke Lagu Disukai' : 'Dihapus dari Lagu Disukai',
    ),
  );
}

/// Dialog nama playlist (buat baru / ganti nama). Null bila dibatalkan.
Future<String?> showPlaylistNameDialog(
  BuildContext context, {
  String initial = '',
}) {
  final controller = TextEditingController(text: initial);
  final creating = initial.isEmpty;
  void submit(BuildContext ctx) {
    final name = controller.text.trim();
    if (name.isNotEmpty) Navigator.pop(ctx, name);
  }

  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(creating ? 'Playlist baru' : 'Ganti nama playlist'),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 100,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => submit(ctx),
        decoration: const InputDecoration(hintText: 'Nama playlist'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => submit(ctx),
          child: Text(creating ? 'Buat' : 'Simpan'),
        ),
      ],
    ),
  );
}

/// Buat playlist baru lalu buka halamannya. Mengembalikan playlist bila berhasil.
Future<PlaylistEntity?> createPlaylist(
  BuildContext context,
  WidgetRef ref, {
  bool open = true,
}) async {
  final name = await showPlaylistNameDialog(context);
  if (name == null) return null;
  final result = await ref.read(playlistActionsProvider).create(name);
  if (!context.mounted) return null;
  return result.fold(
    (e) {
      showSnack(context, errorMessage(e));
      return null;
    },
    (p) {
      if (open) openPlaylist(context, p.id);
      return p;
    },
  );
}

void openPlaylist(BuildContext context, int id) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => PlaylistDetailPage(playlistId: id)));

/// Lembar pilih playlist untuk menambahkan [song]; bisa langsung buat playlist baru.
Future<void> showAddToPlaylistSheet(
  BuildContext context,
  WidgetRef ref,
  SongEntity song,
) {
  Future<void> add(BuildContext ctx, PlaylistEntity p) async {
    Navigator.pop(ctx);
    if (p.contains(song.id)) {
      showSnack(context, 'Lagu sudah ada di "${p.name}"');
      return;
    }
    final result = await ref
        .read(playlistActionsProvider)
        .addSong(p.id, song.id);
    if (!context.mounted) return;
    showSnack(
      context,
      result.fold(errorMessage, (_) => 'Ditambahkan ke "${p.name}"'),
    );
  }

  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final playlists = ref.watch(playlistsProvider);
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Tambah ke playlist',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
              ),
              ListTile(
                leading: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Icon(Icons.add_rounded, color: AppColors.text),
                ),
                title: const Text('Playlist baru'),
                onTap: () async {
                  final p = await createPlaylist(ctx, ref, open: false);
                  if (p != null && ctx.mounted) await add(ctx, p);
                },
              ),
              ...playlists.when(
                data: (list) => [
                  for (final p in list)
                    ListTile(
                      leading: PlaylistCover(playlist: p, size: 48),
                      title: Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text('${p.songs.length} lagu'),
                      trailing: p.contains(song.id)
                          ? const Icon(
                              Icons.check_circle_rounded,
                              color: AppColors.accent,
                            )
                          : null,
                      onTap: () => add(ctx, p),
                    ),
                ],
                loading: () => const [
                  Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (e, _) => [
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(errorMessage(e)),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Menu "⋯" lagu server: suka, tambah ke playlist, dan (di halaman playlist)
/// hapus dari playlist.
class SongMenuButton extends ConsumerWidget {
  const SongMenuButton({super.key, required this.song, this.playlist});
  final SongEntity song;
  final PlaylistEntity? playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (song.isLocal) return const SizedBox.shrink();
    final liked = ref.watch(likedIdsProvider).contains(song.id);
    final p = playlist;
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Opsi lain',
      icon: const Icon(Icons.more_horiz_rounded, color: AppColors.textMuted),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: () => showAddToPlaylistSheet(context, ref, song),
          child: const ListTile(
            leading: Icon(Icons.playlist_add_rounded),
            title: Text('Tambah ke playlist'),
          ),
        ),
        PopupMenuItem(
          value: () => toggleLike(context, ref, song),
          child: ListTile(
            leading: Icon(
              liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            ),
            title: Text(
              liked ? 'Hapus dari Lagu Disukai' : 'Simpan ke Lagu Disukai',
            ),
          ),
        ),
        if (p != null)
          PopupMenuItem(
            value: () async {
              final r = await ref
                  .read(playlistActionsProvider)
                  .removeSong(p.id, song.id);
              if (context.mounted) {
                showSnack(
                  context,
                  r.fold(errorMessage, (_) => 'Dihapus dari "${p.name}"'),
                );
              }
            },
            child: const ListTile(
              leading: Icon(Icons.remove_circle_outline_rounded),
              title: Text('Hapus dari playlist ini'),
            ),
          ),
      ],
    );
  }
}
