import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/search_select_field.dart';
import '../../../music_player/domain/entities/song_entity.dart';
import '../../../music_player/presentation/providers/music_providers.dart';
import '../providers/admin_providers.dart';
import '../widgets/admin_common.dart';

/// Halaman admin **Kelola Lagu**: cari, edit, dan hapus lagu publik, per halaman.
class AdminSongsPage extends ConsumerStatefulWidget {
  const AdminSongsPage({super.key});

  @override
  ConsumerState<AdminSongsPage> createState() => _AdminSongsPageState();
}

class _AdminSongsPageState extends ConsumerState<AdminSongsPage> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';
  int _page = 0;

  @override
  void dispose() {
    _search.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      setState(() {
        _query = v.trim();
        _page = 0;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final key = (page: _page, query: _query);
    final songsAsync = ref.watch(adminSongsProvider(key));
    final total = songsAsync.valueOrNull?.total ?? 0;
    final pages = (total / adminSongsPageSize).ceil();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: const Text(
          'Kelola Lagu',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _search,
              onChanged: _onSearch,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Cari judul, penyanyi, album, atau genre',
              ),
            ),
          ),
          Expanded(
            child: songsAsync.when(
              skipLoadingOnReload: true,
              data: (page) {
                if (page.songs.isEmpty) {
                  return Center(
                    child: Text(
                      _query.isEmpty
                          ? 'Belum ada lagu publik.'
                          : 'Tidak ada lagu yang cocok.',
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  );
                }
                return RefreshIndicator(
                  color: AppColors.accent,
                  onRefresh: () async => ref.invalidate(adminSongsProvider),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    itemCount: page.songs.length,
                    itemBuilder: (context, index) =>
                        _AdminSongTile(song: page.songs[index]),
                  ),
                );
              },
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppColors.accent),
              ),
              error: (e, _) => AdminErrorRetry(
                message: e.toString().replaceFirst('Exception: ', ''),
                onRetry: () => ref.invalidate(adminSongsProvider),
              ),
            ),
          ),
          if (pages > 1)
            _Pager(
              page: _page,
              pages: pages,
              total: total,
              onPage: (p) => setState(() => _page = p),
            ),
        ],
      ),
    );
  }
}

/// Navigasi halaman: ‹ 1 … 4 5 6 … 12 › beserta jumlah lagu.
class _Pager extends StatelessWidget {
  const _Pager({
    required this.page,
    required this.pages,
    required this.total,
    required this.onPage,
  });
  final int page;
  final int pages;
  final int total;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    // Halaman pertama, terakhir, dan dua di sekitar halaman aktif.
    final shown = {
      0,
      pages - 1,
      for (var i = page - 2; i <= page + 2; i++)
        if (i >= 0 && i < pages) i,
    }.toList()..sort();
    final from = page * adminSongsPageSize + 1;
    final to = (from + adminSongsPageSize - 1).clamp(from, total);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$from–$to dari $total lagu',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Sebelumnya',
                  onPressed: page > 0 ? () => onPage(page - 1) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                for (final (i, p) in shown.indexed) ...[
                  if (i > 0 && p - shown[i - 1] > 1)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '…',
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    ),
                  p == page
                      ? FilledButton(
                          onPressed: null,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(40, 36),
                            padding: EdgeInsets.zero,
                          ),
                          child: Text('${p + 1}'),
                        )
                      : TextButton(
                          onPressed: () => onPage(p),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(40, 36),
                            padding: EdgeInsets.zero,
                          ),
                          child: Text('${p + 1}'),
                        ),
                ],
                IconButton(
                  tooltip: 'Berikutnya',
                  onPressed: page < pages - 1 ? () => onPage(page + 1) : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminSongTile extends ConsumerWidget {
  const _AdminSongTile({required this.song});
  final SongEntity song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: song.coverImageUrl != null
                ? Image.network(
                    song.coverImageUrl!,
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _placeholder(),
                  )
                : _placeholder(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  song.artist,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.edit_outlined,
              color: AppColors.textMuted,
              size: 20,
            ),
            onPressed: () => showDialog(
              context: context,
              builder: (_) => _EditSongDialog(song: song),
            ),
          ),
          IconButton(
            icon: const Icon(
              Icons.delete_outline,
              color: AppColors.danger,
              size: 20,
            ),
            onPressed: () => _confirmDelete(context, ref),
          ),
        ],
      ),
    );
  }

  Widget _placeholder() => Container(
    width: 48,
    height: 48,
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(4),
    ),
    child: const Icon(Icons.music_note, color: AppColors.textMuted),
  );

  void _confirmDelete(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Hapus Lagu', style: TextStyle(color: Colors.white)),
        content: Text(
          'Hapus "${song.title}" dari server? Tindakan ini permanen.',
          style: const TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text(
              'Batal',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final result = await ref
                  .read(adminRepositoryProvider)
                  .deleteSong(int.parse(song.id));
              ref.invalidate(adminSongsProvider);
              refreshCatalog(ref.invalidate);
              if (ctx.mounted) Navigator.pop(ctx);
              result.fold(
                (e) => messenger.showSnackBar(
                  SnackBar(
                    content: Text(e.toString().replaceFirst('Exception: ', '')),
                  ),
                ),
                (_) => messenger.showSnackBar(
                  const SnackBar(
                    content: Text('Lagu dihapus'),
                    backgroundColor: AppColors.accent,
                  ),
                ),
              );
            },
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
  }
}

class _EditSongDialog extends ConsumerStatefulWidget {
  const _EditSongDialog({required this.song});
  final SongEntity song;

  @override
  ConsumerState<_EditSongDialog> createState() => _EditSongDialogState();
}

class _EditSongDialogState extends ConsumerState<_EditSongDialog> {
  late final _title = TextEditingController(text: widget.song.title);
  late String? _artist = widget.song.artist;
  late String? _album = widget.song.album;
  late final List<String> _genres = widget.song.genres;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _addGenre(String? g) {
    final v = g?.trim() ?? '';
    if (v.isEmpty || _genres.any((x) => x.toLowerCase() == v.toLowerCase())) {
      return;
    }
    setState(() => _genres.add(v));
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final artist = _artist?.trim() ?? '';
    if (title.isEmpty || artist.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Judul dan penyanyi wajib diisi')),
      );
      return;
    }
    setState(() => _saving = true);
    final result = await ref
        .read(adminRepositoryProvider)
        .updateSong(
          int.parse(widget.song.id),
          title: title,
          artist: artist,
          album: _album?.trim() ?? '',
          genre: _genres.join(', '),
        );
    if (!mounted) return;
    result.fold(
      (e) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      },
      (_) {
        ref.invalidate(adminSongsProvider);
        refreshCatalog(ref.invalidate);
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Lagu diperbarui'),
            backgroundColor: AppColors.accent,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final genres = ref.watch(genresProvider);
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text('Edit Lagu', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AdminDialogField(controller: _title, label: 'Judul'),
              const SizedBox(height: 12),
              SearchSelectField(
                label: 'Penyanyi',
                icon: Icons.person_outline_rounded,
                value: _artist,
                options: ref.watch(artistNamesProvider).valueOrNull ?? const [],
                onChanged: (v) => setState(() => _artist = v),
              ),
              const SizedBox(height: 12),
              SearchSelectField(
                label: 'Album (opsional)',
                icon: Icons.album_outlined,
                value: _album,
                options: ref.watch(albumNamesProvider).valueOrNull ?? const [],
                clearable: true,
                helperText: 'Pilih album yang ada atau buat baru',
                onChanged: (v) => setState(() => _album = v),
              ),
              const SizedBox(height: 12),
              if (_genres.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final g in _genres)
                      InputChip(
                        label: Text(g),
                        onDeleted: () => setState(() => _genres.remove(g)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              SearchSelectField(
                label: _genres.isEmpty ? 'Genre (opsional)' : 'Tambah genre',
                icon: Icons.category_outlined,
                value: null,
                options: [
                  for (final g in genres.valueOrNull ?? const <String>[])
                    if (!_genres.any((x) => x.toLowerCase() == g.toLowerCase()))
                      g,
                ],
                loading: genres.isLoading,
                helperText: 'Boleh lebih dari satu genre',
                onChanged: _addGenre,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text(
            'Batal',
            style: TextStyle(color: AppColors.textMuted),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: Colors.black,
          ),
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    color: Colors.black,
                    strokeWidth: 2,
                  ),
                )
              : const Text('Simpan'),
        ),
      ],
    );
  }
}
