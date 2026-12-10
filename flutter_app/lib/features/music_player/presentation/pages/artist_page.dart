import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../domain/entities/album_entity.dart';
import '../../domain/entities/artist_entity.dart';
import '../../domain/entities/song_entity.dart';
import '../providers/music_providers.dart';
import '../providers/playlist_providers.dart' show errorMessage;
import '../widgets/album_card.dart';
import '../widgets/media_card.dart';
import '../widgets/song_cover.dart';
import '../widgets/song_tile.dart';

/// Album yang muncul di lagu-lagu [songs] (urut kemunculan).
List<AlbumEntity> albumsOf(List<SongEntity> songs) {
  final byName = <String, List<SongEntity>>{};
  for (final s in songs) {
    final name = s.album?.trim() ?? '';
    if (name.isNotEmpty) byName.putIfAbsent(name, () => []).add(s);
  }
  return [
    for (final e in byName.entries)
      AlbumEntity(
        name: e.key,
        artist: e.value.first.artist,
        coverImageUrl: e.value
            .map((s) => s.coverImageUrl)
            .whereType<String>()
            .firstOrNull,
        songCount: e.value.length,
        totalSeconds: e.value.fold(0, (sum, s) => sum + s.duration),
      ),
  ];
}

/// Detail artis: lagu terpopuler dan albumnya.
class ArtistPage extends ConsumerWidget {
  const ArtistPage({
    super.key,
    required this.name,
    this.coverUrl,
    this.highlightSongId,
  });

  final String name;
  final String? coverUrl;
  final String? highlightSongId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= Breakpoints.tablet;
    final pad = wide ? 32.0 : 16.0;
    final songsAsync = ref.watch(artistSongsProvider(name));
    final songs = songsAsync.valueOrNull ?? const <SongEntity>[];
    final artist = ref.watch(artistProvider(name)).valueOrNull;
    final cover =
        artist?.coverImageUrl ??
        coverUrl ??
        songs.map((s) => s.coverImageUrl).whereType<String>().firstOrNull;
    final backdrop = artist?.backdropUrl;
    final about = artist?.description ?? '';
    final user = ref.watch(authStateProvider).value;
    final isAdmin = user?.role == 'admin' && !ref.watch(isOfflineModeProvider);
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final player = ref.read(audioPlayerControllerProvider);
    final albums = albumsOf(songs);

    final avatar = DecoratedBox(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 32,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipOval(
        child: SongCover(
          url: cover,
          size: wide ? 200 : (width * 0.5).clamp(140, 220),
          radius: 0,
          icon: Icons.person_rounded,
        ),
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Artis',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.text,
            fontSize: wide ? (width >= Breakpoints.desktop ? 64 : 44) : 30,
            fontWeight: FontWeight.w900,
            letterSpacing: -1,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          songsAsync.hasValue ? '${songs.length} lagu' : '',
          style: const TextStyle(color: AppColors.text),
        ),
      ],
    );

    return Scaffold(
      // Backdrop tampil sampai ke belakang AppBar; AppBar jadi gelap saat digulir.
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(name),
        backgroundColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.scrolledUnder)
              ? AppColors.background
              : Colors.transparent,
        ),
        actions: [
          if (isAdmin)
            IconButton(
              tooltip: 'Edit artis',
              icon: const Icon(Icons.edit_rounded),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => EditArtistDialog(name: name, artist: artist),
              ),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (backdrop != null)
              // Backdrop ala halaman artis: gambar lebar, nama besar di bawahnya.
              Container(
                width: double.infinity,
                height: top + (wide ? 300 : 220),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  image: DecorationImage(
                    image: NetworkImage(backdrop),
                    fit: BoxFit.cover,
                    alignment: const Alignment(0, -0.3),
                  ),
                ),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black26,
                        Colors.transparent,
                        AppColors.background,
                      ],
                      stops: [0, 0.45, 1],
                    ),
                  ),
                  child: Container(
                    padding: EdgeInsets.fromLTRB(pad, top, pad, 20),
                    alignment: Alignment.bottomLeft,
                    child: info,
                  ),
                ),
              )
            else
              Container(
                width: double.infinity,
                padding: EdgeInsets.fromLTRB(pad, top + 8, pad, 20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      AppColors.secondary.withValues(alpha: 0.18),
                      AppColors.background,
                    ],
                  ),
                ),
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          avatar,
                          const SizedBox(width: 28),
                          Expanded(child: info),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(child: avatar),
                          const SizedBox(height: 20),
                          info,
                        ],
                      ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, 8),
              child: Row(
                children: [
                  IconButton.filled(
                    tooltip: 'Putar',
                    iconSize: 32,
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(56),
                    ),
                    onPressed: songs.isEmpty
                        ? null
                        : () => player.playQueue(songs, 0),
                    icon: const Icon(Icons.play_arrow_rounded),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Putar acak',
                    iconSize: 28,
                    onPressed: songs.isEmpty
                        ? null
                        : () => player.playQueue([...songs]..shuffle(), 0),
                    icon: const Icon(Icons.shuffle_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 16, pad, 8),
              child: Text(
                'Populer',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pad - 8),
              child: songsAsync.when(
                data: (songs) => SongColumn(
                  songs: songs,
                  highlightSongId: highlightSongId,
                  tileBuilder: (i, key, highlighted) => SongTile(
                    key: key,
                    song: songs[i],
                    queue: songs,
                    index: i,
                    highlighted: highlighted,
                  ),
                ),
                loading: () => const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => Center(
                  child: TextButton.icon(
                    onPressed: () => ref.invalidate(artistSongsProvider(name)),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Gagal memuat lagu. Coba lagi'),
                  ),
                ),
              ),
            ),
            if (albums.isNotEmpty) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 28, pad, 8),
                child: Text(
                  'Album',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              CardRow(
                pad: pad - 10,
                children: [for (final a in albums) AlbumCard(album: a)],
              ),
            ],
            if (about.isNotEmpty) ...[
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 28, pad, 12),
                child: Text(
                  'Tentang',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                child: _AboutCard(name: name, photo: cover, description: about),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Kartu "Tentang": foto artis + deskripsi singkat.
class _AboutCard extends StatelessWidget {
  const _AboutCard({
    required this.name,
    required this.photo,
    required this.description,
  });
  final String name;
  final String? photo;
  final String description;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 720),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (photo != null)
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Image.network(
                  photo!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(description, style: const TextStyle(height: 1.5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Admin mengubah foto, backdrop, dan deskripsi singkat artis.
class EditArtistDialog extends ConsumerStatefulWidget {
  const EditArtistDialog({super.key, required this.name, this.artist});
  final String name;
  final ArtistEntity? artist;

  @override
  ConsumerState<EditArtistDialog> createState() => _EditArtistDialogState();
}

class _EditArtistDialogState extends ConsumerState<EditArtistDialog> {
  late final _description = TextEditingController(
    text: widget.artist?.description ?? '',
  );
  PlatformFile? _photo;
  PlatformFile? _backdrop;
  bool _saving = false;

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<PlatformFile?> _pick() async {
    final r = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    return r?.files.first;
  }

  UploadImage? _upload(PlatformFile? f) =>
      f == null ? null : (name: f.name, bytes: f.bytes!);

  Future<void> _save() async {
    setState(() => _saving = true);
    final result = await ref
        .read(artistActionsProvider)
        .update(
          widget.name,
          description: _description.text.trim(),
          photo: _upload(_photo),
          backdrop: _upload(_backdrop),
        );
    if (!mounted) return;
    setState(() => _saving = false);
    result.fold(
      (e) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMessage(e)),
          backgroundColor: AppColors.danger,
        ),
      ),
      (_) {
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profil artis disimpan')));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget image(PlatformFile? picked, String? current, IconData icon) {
      if (picked?.bytes != null) {
        return Image.memory(picked!.bytes!, fit: BoxFit.cover);
      }
      return SongCover(url: current, radius: 0, icon: icon);
    }

    Widget editBadge() => const Positioned(
      right: 6,
      bottom: 6,
      child: CircleAvatar(
        radius: 14,
        backgroundColor: Colors.black54,
        child: Icon(Icons.edit_rounded, size: 16, color: AppColors.text),
      ),
    );

    return AlertDialog(
      title: Text('Edit artis: ${widget.name}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Backdrop (gambar lebar di atas halaman artis)'),
              const SizedBox(height: 8),
              InkWell(
                onTap: _saving
                    ? null
                    : () async {
                        final f = await _pick();
                        if (f != null) setState(() => _backdrop = f);
                      },
                borderRadius: BorderRadius.circular(12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: AspectRatio(
                    aspectRatio: 16 / 6,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        image(
                          _backdrop,
                          widget.artist?.backdropUrl,
                          Icons.panorama_rounded,
                        ),
                        editBadge(),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  InkWell(
                    onTap: _saving
                        ? null
                        : () async {
                            final f = await _pick();
                            if (f != null) setState(() => _photo = f);
                          },
                    customBorder: const CircleBorder(),
                    child: SizedBox.square(
                      dimension: 96,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipOval(
                            child: image(
                              _photo,
                              widget.artist?.coverImageUrl,
                              Icons.person_rounded,
                            ),
                          ),
                          editBadge(),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  const Expanded(
                    child: Text(
                      'Foto artis. Ketuk gambar untuk mengganti '
                      '(JPG/PNG/WebP).',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _description,
                enabled: !_saving,
                minLines: 3,
                maxLines: 6,
                maxLength: 600,
                decoration: const InputDecoration(
                  labelText: 'Deskripsi singkat',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Menyimpan…' : 'Simpan'),
        ),
      ],
    );
  }
}

/// Deretan kartu horizontal (bisa digeser dengan sentuh maupun mouse).
class CardRow extends StatelessWidget {
  const CardRow({
    super.key,
    required this.children,
    required this.pad,
    this.cardWidth = 180,
  });

  final List<Widget> children;
  final double pad;
  final double cardWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      // Cover persegi + padding kartu + dua baris teks.
      height: cardWidth + 56,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(
          context,
        ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: pad),
          children: [
            for (final c in children) SizedBox(width: cardWidth, child: c),
          ],
        ),
      ),
    );
  }
}
