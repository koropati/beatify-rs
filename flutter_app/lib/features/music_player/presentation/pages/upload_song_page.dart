import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:dio/dio.dart';
import '../../domain/entities/album_entity.dart';
import '../providers/music_providers.dart';
import '../../../../core/web_files/file_drop.dart';
import '../../../../core/widgets/max_width.dart';
import '../../../../core/widgets/search_select_field.dart';
import '../../../../core/theme/app_theme.dart';

enum _Status { waiting, uploading, done, failed }

class _Track {
  _Track(this.file)
    : title = TextEditingController(text: titleFromFileName(file.name));
  final PlatformFile file;
  final TextEditingController title;
  _Status status = _Status.waiting;
  double progress = 0;
  String? error;
}

/// Upload satu lagu atau banyak sekaligus (.mp3/.opus). Bila nama album diisi,
/// semua lagu masuk album itu (dengan cover yang sama) dan langsung tampil di Home.
class UploadSongPage extends ConsumerStatefulWidget {
  const UploadSongPage({super.key});

  @override
  ConsumerState<UploadSongPage> createState() => _UploadSongPageState();
}

class _UploadSongPageState extends ConsumerState<UploadSongPage> {
  String? _artist;
  String? _genre;
  final _album = TextEditingController();
  final _tracks = <_Track>[];
  PlatformFile? _cover;
  bool _uploading = false;

  @override
  void dispose() {
    _album.dispose();
    for (final t in _tracks) {
      t.title.dispose();
    }
    super.dispose();
  }

  void _snack(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppColors.danger : null,
      ),
    );
  }

  Future<void> _pickAudio() async {
    // Web: filter ekstensi di dialog. Android: picker audio. iOS: Files (picker musik
    // iOS tidak bisa membaca .opus). Hasil tetap disaring ekstensinya di bawah.
    final result = await FilePicker.platform.pickFiles(
      type: kIsWeb
          ? FileType.custom
          : defaultTargetPlatform == TargetPlatform.iOS
          ? FileType.any
          : FileType.audio,
      allowedExtensions: kIsWeb ? supportedAudioExtensions : null,
      allowMultiple: true,
      withData: kIsWeb,
    );
    if (result != null) _addAudio(result.files);
  }

  /// Tambah file audio (dari pemilih file atau diseret ke area pilih file).
  void _addAudio(List<PlatformFile> files) {
    final ok = files.where((f) => isSupportedAudio(f.name)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final skipped = files.length - ok.length;
    final have = _tracks.map((t) => t.file.name).toSet();
    setState(() {
      _tracks.addAll(ok.where((f) => !have.contains(f.name)).map(_Track.new));
    });
    if (skipped > 0) {
      _snack('$skipped file dilewati: hanya .mp3 dan .opus yang didukung');
    }
  }

  Future<void> _pickCover() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (result != null) setState(() => _cover = result.files.first);
  }

  // Web tidak punya path file: kirim dari bytes. Mobile: stream dari path (hemat memori).
  Future<MultipartFile> _multipart(PlatformFile f) async {
    final bytes = f.bytes;
    if (bytes != null) return MultipartFile.fromBytes(bytes, filename: f.name);
    return MultipartFile.fromFile(f.path!, filename: f.name);
  }

  String _errorText(Object e) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map && data['detail'] is String) return data['detail'];
      return e.message ?? 'Koneksi gagal';
    }
    return e.toString();
  }

  Future<void> _upload() async {
    final artist = _artist?.trim() ?? '';
    final pending = _tracks.where((t) => t.status != _Status.done).toList();
    if (artist.isEmpty || pending.isEmpty) {
      _snack('Isi nama artis dan pilih minimal satu file audio', error: true);
      return;
    }
    if (pending.any((t) => t.title.text.trim().isEmpty)) {
      _snack('Judul lagu tidak boleh kosong', error: true);
      return;
    }
    setState(() => _uploading = true);
    final dio = ref.read(dioProvider);
    // Lagu diunggah satu per satu supaya progres jelas dan satu kegagalan tidak
    // membatalkan sisanya.
    for (final t in pending) {
      if (!mounted) return;
      setState(() {
        t.status = _Status.uploading;
        t.progress = 0;
        t.error = null;
      });
      try {
        final form = FormData.fromMap({
          'title': t.title.text.trim(),
          'artist': artist,
          if (_album.text.trim().isNotEmpty) 'album': _album.text.trim(),
          if (_genre != null) 'genre': _genre!.trim(),
          'audio_file': await _multipart(t.file),
          if (_cover != null) 'cover_image': await _multipart(_cover!),
        });
        await dio.post(
          '/songs/upload',
          data: form,
          onSendProgress: (sent, total) {
            if (mounted && total > 0) setState(() => t.progress = sent / total);
          },
        );
        t.status = _Status.done;
      } catch (e) {
        t.status = _Status.failed;
        t.error = _errorText(e);
      }
    }
    if (!mounted) return;
    refreshCatalog(ref.invalidate);
    setState(() => _uploading = false);
    final failed = _tracks.where((t) => t.status == _Status.failed).length;
    if (failed == 0) {
      Navigator.of(context).pop();
      _snack(
        _tracks.length == 1
            ? 'Lagu berhasil diunggah'
            : '${_tracks.length} lagu berhasil diunggah',
      );
    } else {
      _snack(
        '$failed lagu gagal. Tekan Upload untuk mencoba lagi.',
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.desktop;
    final done = _tracks.where((t) => t.status == _Status.done).length;
    final artists = ref.watch(artistNamesProvider);
    final genres = ref.watch(genresProvider);

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: _CoverPicker(
            cover: _cover,
            onTap: _uploading ? null : _pickCover,
          ),
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _album,
          enabled: !_uploading,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Nama album (opsional)',
            helperText: 'Diisi = semua lagu dijadikan satu album',
            prefixIcon: Icon(Icons.album_outlined),
          ),
        ),
        const SizedBox(height: 16),
        SearchSelectField(
          label: 'Artis',
          icon: Icons.person_outline_rounded,
          value: _artist,
          options: artists.valueOrNull ?? const [],
          loading: artists.isLoading,
          enabled: !_uploading,
          onChanged: (v) => setState(() => _artist = v),
        ),
        const SizedBox(height: 16),
        SearchSelectField(
          label: 'Genre (opsional)',
          icon: Icons.category_outlined,
          value: _genre,
          options: genres.valueOrNull ?? const [],
          loading: genres.isLoading,
          enabled: !_uploading,
          clearable: true,
          helperText: 'Dipakai untuk rekomendasi & mix',
          onChanged: (v) => setState(() => _genre = v),
        ),
      ],
    );

    final trackList = FileDropZone(
      enabled: !_uploading,
      onDrop: _addAudio,
      builder: (_, hovering) => Container(
        // Saat file diseret di atas daftar lagu yang sudah terisi.
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: hovering && _tracks.isNotEmpty
                ? AppColors.accent
                : Colors.transparent,
            width: 2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _tracks.isEmpty
                        ? 'Lagu'
                        : 'Lagu (${_tracks.length})${_uploading ? ' · $done selesai' : ''}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (_tracks.isNotEmpty)
                  TextButton.icon(
                    onPressed: _uploading ? null : _pickAudio,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Tambah'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_tracks.isEmpty)
              _DropZone(onTap: _pickAudio, hovering: hovering)
            else
              for (final (i, t) in _tracks.indexed)
                _TrackRow(
                  number: i + 1,
                  track: t,
                  locked: _uploading || t.status == _Status.done,
                  onRemove: () => setState(() {
                    _tracks.remove(t);
                    t.title.dispose();
                  }),
                ),
          ],
        ),
      ),
    );

    return PopScope(
      canPop: !_uploading,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Tutup',
            icon: const Icon(Icons.close_rounded),
            onPressed: _uploading ? null : () => Navigator.of(context).pop(),
          ),
          title: const Text('Upload musik'),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: MaxWidth(
                  width: 1080,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 340, child: details),
                              const SizedBox(width: 32),
                              Expanded(child: trackList),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              trackList,
                              const SizedBox(height: 28),
                              details,
                            ],
                          ),
                  ),
                ),
              ),
              const Divider(),
              MaxWidth(
                width: 1080,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _tracks.isEmpty
                              ? 'Format: .mp3, .opus · maks 100 MB per file'
                              : _album.text.trim().isEmpty
                              ? '${_tracks.length} lagu tanpa album'
                              : '${_tracks.length} lagu → album "${_album.text.trim()}"',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: _uploading ? null : _upload,
                        icon: _uploading
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.onAccent,
                                ),
                              )
                            : const Icon(Icons.cloud_upload_rounded),
                        label: Text(_uploading ? 'Mengunggah…' : 'Upload'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CoverPicker extends StatelessWidget {
  const _CoverPicker({required this.cover, required this.onTap});
  final PlatformFile? cover;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bytes = cover?.bytes;
    return Semantics(
      button: true,
      label: 'Pilih cover album',
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: 200,
            child: bytes != null
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.memory(bytes, fit: BoxFit.cover),
                      const Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: EdgeInsets.all(8),
                          child: CircleAvatar(
                            radius: 18,
                            backgroundColor: Colors.black54,
                            child: Icon(
                              Icons.edit_rounded,
                              size: 18,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.add_photo_alternate_outlined,
                        size: 40,
                        color: AppColors.textMuted,
                      ),
                      SizedBox(height: 8),
                      Text('Tambah cover'),
                      Text(
                        'opsional',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSubtle,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _DropZone extends StatelessWidget {
  const _DropZone({required this.onTap, this.hovering = false});
  final VoidCallback onTap;

  /// File sedang diseret di atas area ini.
  final bool hovering;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: hovering
          ? AppColors.accent.withValues(alpha: 0.08)
          : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: hovering ? AppColors.accent : AppColors.border,
          width: hovering ? 2 : 1.5,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.library_music_rounded,
                  size: 32,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                hovering ? 'Lepaskan untuk menambahkan' : 'Pilih file audio',
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                kIsWeb
                    ? 'Klik atau seret file ke sini · bisa banyak sekaligus · .mp3 atau .opus'
                    : 'Bisa pilih banyak sekaligus · .mp3 atau .opus',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.number,
    required this.track,
    required this.locked,
    required this.onRemove,
  });
  final int number;
  final _Track track;
  final bool locked;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final size = track.file.size / (1024 * 1024);
    final (icon, color) = switch (track.status) {
      _Status.waiting => (Icons.schedule_rounded, AppColors.textSubtle),
      _Status.uploading => (Icons.cloud_upload_outlined, AppColors.accent),
      _Status.done => (Icons.check_circle_rounded, AppColors.accent),
      _Status.failed => (Icons.error_rounded, AppColors.danger),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: track.status == _Status.failed
              ? AppColors.danger
              : AppColors.border,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 24,
                child: Text(
                  '$number',
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: track.title,
                  enabled: !locked,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    hintText: 'Judul lagu',
                    helperText:
                        '${track.file.name} · ${size.toStringAsFixed(1)} MB',
                    helperMaxLines: 1,
                    contentPadding: const EdgeInsets.symmetric(vertical: 6),
                  ),
                ),
              ),
              Icon(
                icon,
                color: color,
                size: 20,
                semanticLabel: track.status.name,
              ),
              IconButton(
                tooltip: 'Hapus dari daftar',
                onPressed: locked ? null : onRemove,
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ],
          ),
          if (track.status == _Status.uploading)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 8, 4),
              child: LinearProgressIndicator(
                value: track.progress,
                minHeight: 4,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          if (track.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 8, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  track.error!,
                  style: const TextStyle(color: AppColors.danger, fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
