import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import '../providers/music_providers.dart';
import '../providers/local_playlist_providers.dart';
import '../../domain/entities/song_entity.dart';
import '../../domain/entities/local_playlist_entity.dart';
import 'local_playlist_detail_page.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/web_files/web_files.dart';
import '../../domain/entities/album_entity.dart' show supportedAudioExtensions;

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key});

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  int _currentTab = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        setState(() => _currentTab = _tabController.index);
      }
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: const Text(
          'Musik Perangkat',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        actions: [
          if (_currentTab == 1)
            IconButton(
              icon: const Icon(Icons.add, color: Colors.white),
              onPressed: () => _showCreatePlaylistDialog(context),
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: AppColors.textMuted,
          indicatorColor: AppColors.accent,
          indicatorWeight: 2,
          tabs: const [
            Tab(text: 'Lagu'),
            Tab(text: 'Playlist'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [_SongsTab(), _PlaylistsTab()],
      ),
    );
  }

  void _showCreatePlaylistDialog(BuildContext context) {
    final nameController = TextEditingController();
    String? pickedPath;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text(
            'Playlist Baru',
            style: TextStyle(color: Colors.white),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!kIsWeb)
                GestureDetector(
                  onTap: () async {
                    final result = await FilePicker.platform.pickFiles(
                      type: FileType.image,
                    );
                    if (result?.files.single.path != null) {
                      setState(() => pickedPath = result!.files.single.path);
                    }
                  },
                  child: Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(8),
                      image: pickedPath != null
                          ? DecorationImage(
                              image: FileImage(File(pickedPath!)),
                              fit: BoxFit.cover,
                            )
                          : null,
                    ),
                    child: pickedPath == null
                        ? const Icon(
                            Icons.add_photo_alternate,
                            color: AppColors.textMuted,
                            size: 32,
                          )
                        : null,
                  ),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: nameController,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  hintText: 'Nama playlist',
                  hintStyle: const TextStyle(color: AppColors.textSubtle),
                  filled: true,
                  fillColor: AppColors.surfaceHigh,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(4),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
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
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.black,
              ),
              onPressed: () async {
                final name = nameController.text.trim();
                if (name.isEmpty) return;
                final result = await ref
                    .read(createLocalPlaylistUseCaseProvider)
                    .call(name, coverImagePath: pickedPath);
                result.fold(
                  (e) => ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('Error: $e'))),
                  (_) => ref.invalidate(localPlaylistsProvider),
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Buat'),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Songs Tab ────────────────────────────────────────────────────────────────

/// Web: salin file/folder musik pilihan pengguna ke penyimpanan browser.
Future<void> _importMusic(
  BuildContext context,
  WidgetRef ref, {
  bool folder = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final added = await importWebFiles(
      'music',
      extensions: supportedAudioExtensions,
      folder: folder,
    );
    if (added.isEmpty) return;
    ref.invalidate(localSongsProvider);
    messenger.showSnackBar(
      SnackBar(content: Text('${added.length} lagu ditambahkan ke Library')),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text('Gagal menambahkan musik: $e'),
        backgroundColor: AppColors.danger,
      ),
    );
  }
}

class _WebImportButtons extends ConsumerWidget {
  const _WebImportButtons();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.end,
      children: [
        FilledButton.icon(
          onPressed: () => _importMusic(context, ref),
          icon: const Icon(Icons.audio_file_outlined),
          label: const Text('Tambah lagu'),
        ),
        OutlinedButton.icon(
          onPressed: () => _importMusic(context, ref, folder: true),
          icon: const Icon(Icons.create_new_folder_outlined),
          label: const Text('Tambah folder'),
        ),
      ],
    );
  }
}

class _SongsTab extends ConsumerWidget {
  const _SongsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songsAsync = ref.watch(localSongsProvider);

    return songsAsync.when(
      data: (songs) {
        if (songs.isEmpty) {
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.library_music_outlined,
                    size: 64,
                    color: AppColors.textSubtle,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Belum ada lagu lokal',
                    style: TextStyle(
                      color: AppColors.text,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    kIsWeb
                        ? 'Pilih file atau satu folder musik (.mp3, .opus) dari '
                              'perangkatmu. Lagu disimpan di browser ini, jadi tetap '
                              'ada saat Beatify dibuka lagi.'
                        : 'Tambahkan file audio ke perangkat untuk melihatnya di sini.',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 14),
                    textAlign: TextAlign.center,
                  ),
                  if (kIsWeb) ...[
                    const SizedBox(height: 20),
                    const _WebImportButtons(),
                  ],
                ],
              ),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
          itemCount: songs.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${songs.length} lagu',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (kIsWeb) const Flexible(child: _WebImportButtons()),
                  ],
                ),
              );
            }
            return _LocalSongTile(song: songs[index - 1], allSongs: songs);
          },
        );
      },
      loading: () => const Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      ),
      error: (e, _) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline,
              color: AppColors.textMuted,
              size: 48,
            ),
            const SizedBox(height: 12),
            const Text(
              'Gagal memuat musik lokal',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              e.toString().replaceFirst('Exception: ', ''),
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _LocalSongTile extends ConsumerWidget {
  const _LocalSongTile({required this.song, required this.allSongs});
  final SongEntity song;
  final List<SongEntity> allSongs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentSong = ref.watch(currentSongProvider);
    final isCurrentSong = currentSong?.id == song.id;

    return InkWell(
      onTap: () {
        final idx = allSongs.indexWhere((s) => s.id == song.id);
        ref
            .read(audioPlayerControllerProvider)
            .playQueue(allSongs, idx == -1 ? 0 : idx);
      },
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            _buildSongCover(song.coverImagePath),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    style: TextStyle(
                      color: isCurrentSong ? AppColors.accent : Colors.white,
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
            if (isCurrentSong)
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(Icons.equalizer, color: AppColors.accent, size: 20),
              ),
            IconButton(
              icon: const Icon(
                Icons.more_vert,
                color: AppColors.textMuted,
                size: 20,
              ),
              onPressed: () => _showSongOptions(context, ref),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSongCover(String? path) {
    if (path != null) {
      final file = File(path);
      if (!kIsWeb && file.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.file(file, width: 52, height: 52, fit: BoxFit.cover),
        );
      }
    }
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Icon(Icons.music_note, color: AppColors.textMuted),
    );
  }

  void _showSongOptions(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (ctx) => _LocalSongOptionsSheet(song: song),
    );
  }
}

class _LocalSongOptionsSheet extends ConsumerWidget {
  const _LocalSongOptionsSheet({required this.song});
  final SongEntity song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onlineAsync = ref.watch(onlineSongsProvider);
    final overridesAsync = ref.watch(localSongOverridesProvider);

    final online = onlineAsync.valueOrNull ?? const [];
    final overrides = overridesAsync.valueOrNull ?? const [];
    int? backendSongId;
    for (final o in overrides) {
      if (o.songId == song.id) {
        backendSongId = o.backendSongId;
        break;
      }
    }
    final isPublished = ref
        .read(isLocalSongPublishedProvider)
        .call(song, online, backendSongId: backendSongId);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                song.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Divider(color: AppColors.surfaceHigh, height: 1),
            ListTile(
              leading: const Icon(Icons.edit_outlined, color: Colors.white),
              title: const Text(
                'Edit info lagu',
                style: TextStyle(color: Colors.white),
              ),
              subtitle: const Text(
                'Ubah judul, penyanyi, album, cover',
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
              onTap: () {
                Navigator.pop(context);
                _showEditDialog(context, ref);
              },
            ),
            if (isPublished)
              const ListTile(
                leading: Icon(Icons.cloud_done, color: AppColors.accent),
                title: Text(
                  'Sudah ada di publik',
                  style: TextStyle(color: AppColors.accent),
                ),
                subtitle: Text(
                  'Lagu ini sudah tersedia di server',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              )
            else
              ListTile(
                leading: const Icon(
                  Icons.cloud_upload_outlined,
                  color: Colors.white,
                ),
                title: const Text(
                  'Upload ke publik',
                  style: TextStyle(color: Colors.white),
                ),
                subtitle: const Text(
                  'Bagikan lagu ini ke server Beatify',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _uploadToPublic(context, ref);
                },
              ),
            ListTile(
              leading: const Icon(Icons.playlist_add, color: Colors.white),
              title: const Text(
                'Tambah ke playlist',
                style: TextStyle(color: Colors.white),
              ),
              onTap: () {
                Navigator.pop(context);
                showModalBottomSheet(
                  context: context,
                  backgroundColor: AppColors.surface,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(12),
                    ),
                  ),
                  builder: (_) => _AddToPlaylistSheet(song: song),
                );
              },
            ),
            if (isOpfsPath(song.uri))
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: AppColors.danger,
                ),
                title: const Text(
                  'Hapus dari Library',
                  style: TextStyle(color: AppColors.danger),
                ),
                subtitle: const Text(
                  'Menghapus salinan lagu di browser ini',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
                onTap: () async {
                  Navigator.pop(context);
                  final (dir, name) = splitOpfsPath(song.uri);
                  await deleteWebFile(dir, name);
                  ref.invalidate(localSongsProvider);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _uploadToPublic(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      ),
    );
    final result = await ref
        .read(uploadLocalSongToPublicUseCaseProvider)
        .call(song);
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    result.fold(
      (e) => messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Upload gagal: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      ),
      (_) {
        ref.invalidate(onlineSongsProvider);
        ref.invalidate(localSongOverridesProvider);
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Berhasil di-upload ke publik!'),
            backgroundColor: AppColors.accent,
          ),
        );
      },
    );
  }

  void _showEditDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (_) => _EditLocalSongDialog(song: song),
    );
  }
}

class _EditLocalSongDialog extends ConsumerStatefulWidget {
  const _EditLocalSongDialog({required this.song});
  final SongEntity song;

  @override
  ConsumerState<_EditLocalSongDialog> createState() =>
      _EditLocalSongDialogState();
}

class _EditLocalSongDialogState extends ConsumerState<_EditLocalSongDialog> {
  late final TextEditingController _titleController;
  late final TextEditingController _artistController;
  late final TextEditingController _albumController;
  final FocusNode _artistFocusNode = FocusNode();
  String? _pickedCoverPath;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.song.title);
    _artistController = TextEditingController(text: widget.song.artist);
    _albumController = TextEditingController(text: widget.song.album ?? '');
  }

  @override
  void dispose() {
    _titleController.dispose();
    _artistController.dispose();
    _albumController.dispose();
    _artistFocusNode.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.image);
    if (result?.files.single.path != null) {
      setState(() => _pickedCoverPath = result!.files.single.path);
    }
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    final artist = _artistController.text.trim();
    if (title.isEmpty || artist.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Judul dan penyanyi wajib diisi')),
      );
      return;
    }
    setState(() => _saving = true);
    final album = _albumController.text.trim();
    final result = await ref
        .read(updateLocalSongMetadataUseCaseProvider)
        .call(
          widget.song.id,
          title: title,
          artist: artist,
          album: album.isEmpty ? null : album,
          coverImagePath: _pickedCoverPath,
        );
    if (!mounted) return;
    await result.fold(
      (e) async {
        setState(() => _saving = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal menyimpan: $e')));
      },
      (_) async {
        ref.invalidate(localSongsProvider);
        // Reflect the edit in the live player (mini player & player page).
        try {
          final refreshed = await ref.read(localSongsProvider.future);
          for (final s in refreshed) {
            if (s.id == widget.song.id) {
              ref.read(applySongMetadataUpdateProvider)(s);
              break;
            }
          }
        } catch (_) {
          /* refresh failure shouldn't block the save UX */
        }
        if (!mounted) return;
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Info lagu diperbarui')));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final existingCover = widget.song.coverImagePath;
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: const Text(
        'Edit Info Lagu',
        style: TextStyle(color: Colors.white),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!kIsWeb)
              GestureDetector(
                onTap: _pickCover,
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(8),
                    image: _coverImage(existingCover),
                  ),
                  child:
                      (_pickedCoverPath == null &&
                          (existingCover == null ||
                              (kIsWeb || !File(existingCover).existsSync())))
                      ? const Icon(
                          Icons.add_photo_alternate,
                          color: AppColors.textMuted,
                          size: 32,
                        )
                      : null,
                ),
              ),
            const SizedBox(height: 16),
            _editField(_titleController, 'Judul'),
            const SizedBox(height: 12),
            _buildArtistField(),
            const SizedBox(height: 12),
            _editField(_albumController, 'Album (opsional)'),
          ],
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

  DecorationImage? _coverImage(String? existingCover) {
    if (_pickedCoverPath != null) {
      return DecorationImage(
        image: FileImage(File(_pickedCoverPath!)),
        fit: BoxFit.cover,
      );
    }
    if (!kIsWeb && existingCover != null && File(existingCover).existsSync()) {
      return DecorationImage(
        image: FileImage(File(existingCover)),
        fit: BoxFit.cover,
      );
    }
    return null;
  }

  Widget _editField(
    TextEditingController controller,
    String label, {
    FocusNode? focusNode,
  }) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: AppColors.textMuted),
        filled: true,
        fillColor: AppColors.surfaceHigh,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: AppColors.accent, width: 2),
        ),
      ),
    );
  }

  // Field penyanyi dengan autocomplete dari daftar penyanyi yang sudah ada.
  Widget _buildArtistField() {
    final knownArtists = ref.watch(knownArtistsProvider);
    return RawAutocomplete<String>(
      textEditingController: _artistController,
      focusNode: _artistFocusNode,
      optionsBuilder: (TextEditingValue value) {
        final query = value.text.trim().toLowerCase();
        if (query.isEmpty) return const Iterable<String>.empty();
        return knownArtists.where((a) {
          final lower = a.toLowerCase();
          return lower != query && lower.contains(query);
        });
      },
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) =>
          _editField(controller, 'Penyanyi', focusNode: focusNode),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          color: AppColors.surfaceHigh,
          elevation: 4,
          borderRadius: BorderRadius.circular(4),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180, maxWidth: 280),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              itemCount: options.length,
              itemBuilder: (context, index) {
                final option = options.elementAt(index);
                return InkWell(
                  onTap: () => onSelected(option),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.person_outline,
                          color: AppColors.textMuted,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            option,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _AddToPlaylistSheet extends ConsumerWidget {
  const _AddToPlaylistSheet({required this.song});
  final SongEntity song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlistsAsync = ref.watch(localPlaylistsProvider);

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              song.title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Divider(color: AppColors.surfaceHigh, height: 1),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              'Tambah ke Playlist',
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
          ),
          playlistsAsync.when(
            data: (playlists) {
              if (playlists.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Belum ada playlist. Buat dulu di tab Playlist.',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                  ),
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: playlists
                    .map(
                      (p) => ListTile(
                        leading: _buildPlaylistThumb(p.coverImagePath),
                        title: Text(
                          p.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          '${p.songs.length} lagu',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                        onTap: () async {
                          final result = await ref
                              .read(addSongToPlaylistUseCaseProvider)
                              .call(p.id, song);
                          ref.invalidate(localPlaylistsProvider);
                          if (context.mounted) {
                            Navigator.pop(context);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  result.isRight()
                                      ? 'Ditambahkan ke "${p.name}"'
                                      : 'Lagu sudah ada di playlist ini',
                                ),
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                      ),
                    )
                    .toList(),
              );
            },
            loading: () => const Padding(
              padding: EdgeInsets.all(16),
              child: CircularProgressIndicator(color: AppColors.accent),
            ),
            error: (_, stackTrace) => const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylistThumb(String? path) {
    if (path != null) {
      final file = File(path);
      if (!kIsWeb && file.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.file(file, width: 40, height: 40, fit: BoxFit.cover),
        );
      }
    }
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh,
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Icon(Icons.queue_music, color: AppColors.accent, size: 22),
    );
  }
}

// ── Playlists Tab ─────────────────────────────────────────────────────────────

class _PlaylistsTab extends ConsumerWidget {
  const _PlaylistsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlistsAsync = ref.watch(localPlaylistsProvider);

    return playlistsAsync.when(
      data: (playlists) {
        if (playlists.isEmpty) {
          return const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.queue_music, size: 72, color: AppColors.surface),
                SizedBox(height: 16),
                Text(
                  'Belum ada playlist',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  'Tekan + untuk membuat playlist baru.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 14),
                ),
              ],
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
          itemCount: playlists.length,
          itemBuilder: (context, index) =>
              _PlaylistTile(playlist: playlists[index]),
        );
      },
      loading: () => const Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      ),
      error: (e, _) => Center(
        child: Text(
          'Error: $e',
          style: const TextStyle(color: AppColors.textMuted),
        ),
      ),
    );
  }
}

class _PlaylistTile extends ConsumerWidget {
  const _PlaylistTile({required this.playlist});
  final LocalPlaylistEntity playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => LocalPlaylistDetailPage(playlist: playlist),
        ),
      ),
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            _buildCover(playlist.coverImagePath),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    playlist.name,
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
                    'Playlist • ${playlist.songs.length} lagu',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(
                Icons.more_vert,
                color: AppColors.textMuted,
                size: 20,
              ),
              onPressed: () => _showOptions(context, ref),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCover(String? path) {
    if (path != null) {
      final file = File(path);
      if (!kIsWeb && file.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.file(file, width: 52, height: 52, fit: BoxFit.cover),
        );
      }
    }
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Icon(Icons.queue_music, color: AppColors.accent, size: 28),
    );
  }

  void _showOptions(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                playlist.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const Divider(color: AppColors.surfaceHigh, height: 1),
            ListTile(
              leading: const Icon(Icons.play_arrow, color: Colors.white),
              title: const Text(
                'Putar semua',
                style: TextStyle(color: Colors.white),
              ),
              onTap: () {
                Navigator.pop(ctx);
                if (playlist.songs.isNotEmpty) {
                  ref
                      .read(audioPlayerControllerProvider)
                      .playQueue(playlist.songs, 0);
                }
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline,
                color: AppColors.danger,
              ),
              title: const Text(
                'Hapus playlist',
                style: TextStyle(color: AppColors.danger),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDelete(context, ref);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text(
          'Hapus Playlist',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Hapus "${playlist.name}"? Lagu di dalamnya tidak ikut terhapus.',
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
              await ref
                  .read(deleteLocalPlaylistUseCaseProvider)
                  .call(playlist.id);
              ref.invalidate(localPlaylistsProvider);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
  }
}
