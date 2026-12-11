import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../auth/domain/entities/user_entity.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../auth/presentation/widgets/auth_fields.dart';
import '../../../music_player/domain/entities/song_entity.dart';
import '../../../music_player/presentation/providers/music_providers.dart';
import '../../../../core/widgets/search_select_field.dart';
import '../providers/admin_providers.dart';
import '../widgets/ai_settings_card.dart';
import '../../../../core/theme/app_theme.dart';

class AdminDashboardPage extends ConsumerWidget {
  const AdminDashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          backgroundColor: AppColors.background,
          elevation: 0,
          title: const Text(
            'Users',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Builder(
                builder: (context) =>
                    MediaQuery.sizeOf(context).width >= Breakpoints.tablet
                    ? FilledButton.icon(
                        onPressed: () => _showCreateUser(context),
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        label: const Text('Tambah user'),
                      )
                    : IconButton.filled(
                        tooltip: 'Tambah user',
                        onPressed: () => _showCreateUser(context),
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                      ),
              ),
            ),
          ],
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: AppColors.textMuted,
            indicatorColor: AppColors.accent,
            tabs: [
              Tab(text: 'Pengguna'),
              Tab(text: 'Lagu Publik'),
              Tab(text: 'Pengaturan'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [_UsersTab(), _SongsTab(), _SettingsTab()],
        ),
      ),
    );
  }
}

// ── Users management ──────────────────────────────────────────────────────────

class _UsersTab extends ConsumerWidget {
  const _UsersTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usersAsync = ref.watch(allUsersProvider);

    return usersAsync.when(
      data: (users) => RefreshIndicator(
        color: AppColors.accent,
        onRefresh: () async => ref.invalidate(allUsersProvider),
        child: users.isEmpty
            ? ListView(
                children: const [
                  SizedBox(height: 120),
                  Icon(
                    Icons.group_outlined,
                    size: 48,
                    color: AppColors.textMuted,
                  ),
                  SizedBox(height: 12),
                  Text('Belum ada user lain', textAlign: TextAlign.center),
                  SizedBox(height: 16),
                  Center(child: _CreateUserButton()),
                ],
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                itemCount: users.length,
                itemBuilder: (context, index) => _UserCard(user: users[index]),
              ),
      ),
      loading: () => const Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      ),
      error: (e, _) => _ErrorRetry(
        message: e.toString().replaceFirst('Exception: ', ''),
        onRetry: () => ref.invalidate(allUsersProvider),
      ),
    );
  }
}

class _CreateUserButton extends StatelessWidget {
  const _CreateUserButton();

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: () => _showCreateUser(context),
    icon: const Icon(Icons.person_add_alt_1_rounded),
    label: const Text('Tambah user'),
  );
}

class _UserCard extends ConsumerWidget {
  const _UserCard({required this.user});
  final UserEntity user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.surfaceHigh),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: AppColors.surface,
            backgroundImage: user.profilePictureUrl != null
                ? NetworkImage(user.profilePictureUrl!)
                : null,
            child: user.profilePictureUrl == null
                ? Text(
                    user.username[0].toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.username,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  user.email,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    _Pill(
                      label: user.role == 'admin' ? 'Admin' : 'User',
                      color: user.role == 'admin'
                          ? const Color(0xFF9C27B0)
                          : AppColors.border,
                    ),
                    const SizedBox(width: 6),
                    _Pill(
                      label: user.isVerified ? 'Verified' : 'Unverified',
                      color: user.isVerified
                          ? AppColors.accent
                          : const Color(0xFFB0772F),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined, color: AppColors.textMuted),
            onPressed: () => showDialog(
              context: context,
              builder: (_) => _EditUserDialog(user: user),
            ),
          ),
        ],
      ),
    );
  }
}

void _showCreateUser(BuildContext context) =>
    showDialog(context: context, builder: (_) => const _EditUserDialog());

/// Edit pengguna, atau tambah pengguna baru bila [user] null.
class _EditUserDialog extends ConsumerStatefulWidget {
  const _EditUserDialog({this.user});
  final UserEntity? user;

  @override
  ConsumerState<_EditUserDialog> createState() => _EditUserDialogState();
}

class _EditUserDialogState extends ConsumerState<_EditUserDialog> {
  late final TextEditingController _username;
  late final TextEditingController _email;
  final _password = TextEditingController();
  bool get _isCreate => widget.user == null;
  late String _role;
  late bool _isVerified;
  PlatformFile? _photo;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final user = widget.user;
    _username = TextEditingController(text: user?.username);
    _email = TextEditingController(text: user?.email);
    _role = user?.role == 'admin' ? 'admin' : 'user';
    // Akun buatan admin langsung terverifikasi (bisa diubah).
    _isVerified = user?.isVerified ?? true;
  }

  @override
  void dispose() {
    _username.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _snack(String text, {bool error = false}) =>
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(text),
          backgroundColor: error ? AppColors.danger : AppColors.accent,
        ),
      );

  Future<void> _pickPhoto() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    final file = result?.files.single;
    if (file?.bytes != null) setState(() => _photo = file);
  }

  Future<void> _save() async {
    final username = _username.text.trim();
    final email = _email.text.trim();
    if (username.isEmpty || email.isEmpty) {
      _snack('Username dan email wajib diisi', error: true);
      return;
    }
    if (_isCreate && _password.text.length < 6) {
      _snack('Password minimal 6 karakter', error: true);
      return;
    }
    setState(() => _saving = true);
    final repo = ref.read(adminRepositoryProvider);
    final result = _isCreate
        ? await repo.createUser(
            username: username,
            email: email,
            password: _password.text,
            role: _role,
            isVerified: _isVerified,
          )
        : await repo.updateUser(
            widget.user!.id,
            username: username,
            email: email,
            role: _role,
            isVerified: _isVerified,
          );
    final saved = result.fold((e) {
      if (mounted) {
        setState(() => _saving = false);
        _snack(e.toString().replaceFirst('Exception: ', ''), error: true);
      }
      return null;
    }, (u) => u);
    if (saved == null) return;
    // Foto diunggah setelah data tersimpan (akun baru butuh id-nya dulu).
    String? photoError;
    final photo = _photo;
    if (photo != null) {
      final r = await repo.uploadUserPicture(
        saved.id,
        photo.bytes!,
        photo.name,
      );
      photoError = r.fold(
        (e) => e.toString().replaceFirst('Exception: ', ''),
        (_) => null,
      );
    }
    ref.invalidate(allUsersProvider);
    ref.invalidate(unverifiedUsersProvider);
    if (!mounted) return;
    Navigator.pop(context);
    final done = _isCreate ? 'Pengguna dibuat' : 'Pengguna diperbarui';
    photoError == null
        ? _snack(done)
        : _snack('$done, tetapi foto gagal diunggah: $photoError', error: true);
  }

  Widget _avatar() {
    final user = widget.user;
    final ImageProvider? image = _photo != null
        ? MemoryImage(_photo!.bytes!)
        : user?.profilePictureUrl != null
        ? NetworkImage(user!.profilePictureUrl!)
        : null;
    final initial = _username.text.trim().isEmpty
        ? '?'
        : _username.text.trim()[0].toUpperCase();
    return Row(
      children: [
        CircleAvatar(
          radius: 44,
          backgroundColor: AppColors.surfaceHigh,
          backgroundImage: image,
          child: image == null
              ? Text(
                  initial,
                  style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                  ),
                )
              : null,
        ),
        const SizedBox(width: 20),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Foto profil',
                style: TextStyle(
                  color: AppColors.text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'JPG/PNG/WebP, otomatis diperkecil. Opsional.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _pickPhoto,
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: Text(image == null ? 'Unggah foto' : 'Ganti foto'),
                  ),
                  if (_photo != null)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => setState(() => _photo = null),
                      child: const Text('Batalkan'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.tablet;
    Widget pair(Widget a, Widget b) => wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 16),
              Expanded(child: b),
            ],
          )
        : Column(children: [a, const SizedBox(height: 16), b]);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      // Lebar tetap 640 (menyusut otomatis di layar sempit).
      child: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _isCreate ? 'Tambah Pengguna' : 'Edit Pengguna',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tutup',
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              _avatar(),
              const SizedBox(height: 24),
              pair(
                TextField(
                  controller: _username,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Username',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    prefixIcon: Icon(Icons.mail_outline_rounded),
                  ),
                ),
              ),
              if (_isCreate) ...[
                const SizedBox(height: 16),
                PasswordField(controller: _password),
                const Padding(
                  padding: EdgeInsets.only(left: 12, top: 6),
                  child: Text(
                    'Minimal 6 karakter',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              pair(
                DropdownButtonFormField<String>(
                  initialValue: _role,
                  decoration: const InputDecoration(
                    labelText: 'Role',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'user', child: Text('User')),
                    DropdownMenuItem(value: 'admin', child: Text('Admin')),
                  ],
                  onChanged: (v) => setState(() => _role = v ?? 'user'),
                ),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  title: const Text('Terverifikasi'),
                  subtitle: const Text(
                    'Boleh upload lagu',
                    style: TextStyle(fontSize: 12),
                  ),
                  value: _isVerified,
                  onChanged: (v) => setState(() => _isVerified = v),
                ),
              ),
              const SizedBox(height: 28),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Batal'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.onAccent,
                            ),
                          )
                        : const Icon(Icons.check_rounded),
                    label: Text(_isCreate ? 'Buat pengguna' : 'Simpan'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Site settings ─────────────────────────────────────────────────────────────

class _SettingsTab extends ConsumerStatefulWidget {
  const _SettingsTab();

  @override
  ConsumerState<_SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends ConsumerState<_SettingsTab> {
  bool _saving = false;

  Future<void> _setRegistration(bool open) async {
    setState(() => _saving = true);
    final result = await ref
        .read(adminRepositoryProvider)
        .setRegistrationOpen(open);
    if (!mounted) return;
    setState(() => _saving = false);
    result.fold(
      (e) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: AppColors.danger,
        ),
      ),
      (_) {
        ref.invalidate(registrationOpenProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(open ? 'Pendaftaran dibuka' : 'Pendaftaran ditutup'),
            backgroundColor: AppColors.accent,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final open = ref.watch(registrationOpenProvider);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 8,
            ),
            secondary: const Icon(Icons.how_to_reg_outlined),
            title: const Text(
              'Buka pendaftaran (Sign Up)',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Bila aktif, tombol "Sign up for free" muncul di halaman login '
              'dan siapa pun bisa membuat akun. Bila nonaktif, hanya admin '
              'yang bisa menambah user.',
            ),
            value: open.valueOrNull ?? false,
            onChanged: open.isLoading || _saving ? null : _setRegistration,
          ),
        ),
        const SizedBox(height: 16),
        const AiSettingsCard(),
      ],
    );
  }
}

// ── Songs management ──────────────────────────────────────────────────────────

class _SongsTab extends ConsumerWidget {
  const _SongsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songsAsync = ref.watch(allSongsAdminProvider);

    return songsAsync.when(
      data: (songs) {
        if (songs.isEmpty) {
          return const Center(
            child: Text(
              'Belum ada lagu publik.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 14),
            ),
          );
        }
        return RefreshIndicator(
          color: AppColors.accent,
          onRefresh: () async => ref.invalidate(allSongsAdminProvider),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
            itemCount: songs.length,
            itemBuilder: (context, index) => _AdminSongTile(song: songs[index]),
          ),
        );
      },
      loading: () => const Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      ),
      error: (e, _) => _ErrorRetry(
        message: e.toString().replaceFirst('Exception: ', ''),
        onRetry: () => ref.invalidate(allSongsAdminProvider),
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
              ref.invalidate(allSongsAdminProvider);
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
        ref.invalidate(allSongsAdminProvider);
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
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _DialogField(controller: _title, label: 'Judul'),
            const SizedBox(height: 12),
            SearchSelectField(
              label: 'Penyanyi',
              icon: Icons.person_outline_rounded,
              value: _artist,
              options: ref.watch(songFieldOptionsProvider('artist')),
              onChanged: (v) => setState(() => _artist = v),
            ),
            const SizedBox(height: 12),
            SearchSelectField(
              label: 'Album (opsional)',
              icon: Icons.album_outlined,
              value: _album,
              options: ref.watch(songFieldOptionsProvider('album')),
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

// ── Shared widgets ────────────────────────────────────────────────────────────

InputDecoration _fieldDecoration(String label) => InputDecoration(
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
);

class _DialogField extends StatelessWidget {
  const _DialogField({required this.controller, required this.label});
  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      style: const TextStyle(color: Colors.white),
      decoration: _fieldDecoration(label),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ErrorRetry extends StatelessWidget {
  const _ErrorRetry({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: AppColors.textMuted, size: 48),
          const SizedBox(height: 12),
          Text(
            message,
            style: const TextStyle(color: AppColors.textMuted),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: onRetry,
            child: const Text(
              'Coba lagi',
              style: TextStyle(color: AppColors.accent),
            ),
          ),
        ],
      ),
    );
  }
}
