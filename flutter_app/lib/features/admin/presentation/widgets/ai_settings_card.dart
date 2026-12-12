import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../music_player/presentation/providers/music_providers.dart';
import '../../domain/entities/ai_config_entity.dart';
import '../providers/admin_providers.dart';
import 'admin_common.dart';

/// Bagian AI di halaman Pengaturan admin, berurutan sesuai alur pakai:
/// 1. Provider AI (API key, model, provider aktif),
/// 2. Mix katalog (analisis seluruh katalog: mix & genre),
/// 3. Personalisasi per user (manual per user atau terjadwal).
class AiSettingsSections extends ConsumerStatefulWidget {
  const AiSettingsSections({super.key});

  @override
  ConsumerState<AiSettingsSections> createState() => _AiSettingsSectionsState();
}

class _AiSettingsSectionsState extends ConsumerState<AiSettingsSections> {
  Timer? _poll;
  bool _busy = false;

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  /// Selama ada analisis (katalog atau user) berjalan, status dimuat ulang
  /// tiap 3 detik.
  void _syncPolling() {
    final config = ref.read(aiConfigProvider).valueOrNull;
    final users = ref.read(aiUsersProvider).valueOrNull;
    final running = config == null || users == null
        ? _poll != null
        : config.running || users.any((u) => u.running);
    if (running && _poll == null) {
      _poll = Timer.periodic(const Duration(seconds: 3), (_) {
        ref.invalidate(aiConfigProvider);
        ref.invalidate(aiUsersProvider);
      });
    } else if (!running && _poll != null) {
      _poll!.cancel();
      _poll = null;
      // Analisis selesai: mix & genre baru tampil di beranda/katalog.
      ref.invalidate(homeFeedProvider);
      refreshCatalog(ref.invalidate);
    }
  }

  void _toast(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text.replaceAll('Exception: ', '')),
        backgroundColor: error ? AppColors.danger : AppColors.accent,
      ),
    );
  }

  /// Jalankan aksi admin; sukses → muat ulang [refresh] dan tampilkan [done].
  Future<void> _run(
    Future<dynamic> Function() action, {
    required String done,
    ProviderOrFamily? refresh,
  }) async {
    setState(() => _busy = true);
    final result = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    result.fold((e) => _toast(e.toString(), error: true), (_) {
      ref.invalidate(refresh ?? aiConfigProvider);
      _toast(done);
    });
  }

  Future<void> _update(
    AiProvider p, {
    String? apiKey,
    String? model,
    bool? active,
    required String done,
  }) => _run(
    () => ref
        .read(adminRepositoryProvider)
        .updateAi(p.id, apiKey: apiKey, model: model, active: active),
    done: done,
  );

  Future<void> _configure(AiProvider p) async {
    final saved = await showDialog<(String?, String)>(
      context: context,
      builder: (_) => _ProviderDialog(provider: p),
    );
    if (saved == null) return;
    await _update(
      p,
      apiKey: saved.$1,
      model: saved.$2,
      done: '${p.name} disimpan',
    );
  }

  Future<void> _deleteKey(AiProvider p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus API key ${p.name}?'),
        content: Text(
          'Key yang tersimpan dihapus dari server. Bila ${p.name} sedang '
          'aktif, AI ikut dinonaktifkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok == true) await _update(p, apiKey: '', done: 'API key dihapus');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(aiConfigProvider, (_, _) => _syncPolling());
    ref.listen(aiUsersProvider, (_, _) => _syncPolling());
    final config = ref.watch(aiConfigProvider);
    final c = config.valueOrNull;
    if (c == null) {
      return SettingsSection(
        icon: Icons.hub_outlined,
        title: 'Provider AI',
        subtitle: 'Memuat pengaturan AI…',
        child: config.hasError
            ? AdminErrorRetry(
                message: config.error.toString().replaceAll('Exception: ', ''),
                onRetry: () => ref.invalidate(aiConfigProvider),
              )
            : const LinearProgressIndicator(),
      );
    }
    final repo = ref.read(adminRepositoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          icon: Icons.hub_outlined,
          title: 'Provider AI',
          subtitle:
              'Simpan API key provider yang ingin dipakai, lalu jadikan satu '
              'provider aktif. Provider aktif dipakai untuk semua analisis AI.',
          child: _ProviderGrid(
            config: c,
            busy: _busy,
            onConfigure: _configure,
            onDeleteKey: _deleteKey,
            onActivate: (p, on) => _update(
              p,
              active: on,
              done: on ? '${p.name} aktif' : 'AI dinonaktifkan',
            ),
          ),
        ),
        const SizedBox(height: 16),
        SettingsSection(
          icon: Icons.auto_awesome_outlined,
          title: 'Mix katalog',
          subtitle:
              'AI mengelompokkan seluruh lagu menjadi mix (per penyanyi '
              'beserta band lainnya, genre, campuran genre, tema & mood) dan '
              'melengkapi genre yang masih kosong. Mix tampil di beranda semua '
              'user.',
          child: _CatalogPanel(
            config: c,
            busy: _busy,
            onAnalyze: () => _run(
              repo.runAiAnalysis,
              done: 'Analisis dimulai. Ini bisa memakan beberapa menit.',
            ),
          ),
        ),
        const SizedBox(height: 16),
        SettingsSection(
          icon: Icons.person_search_outlined,
          title: 'Personalisasi per user',
          subtitle:
              'AI membaca riwayat dengar user (sering diputar, disukai, baru '
              'diputar) lalu memilih rekomendasi dan mix pribadi. Hasilnya '
              'digabung dengan rekomendasi statistik di beranda user tersebut.',
          child: _PersonalPanel(
            config: c,
            busy: _busy,
            onSchedule: (hours) => _run(
              () => repo.setAiSchedule(hours),
              done: hours == 0
                  ? 'Analisis otomatis dimatikan'
                  : 'Jadwal analisis disimpan',
            ),
            onAnalyze: (u) => _run(
              () => repo.analyzeUser(u.id),
              done: 'Analisis ${u.username} dimulai',
              refresh: aiUsersProvider,
            ),
          ),
        ),
      ],
    );
  }
}

/// Banner kecil di dalam bagian (mis. "aktifkan provider dulu").
class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: AppColors.warning,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: AppColors.warning, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Provider ──────────────────────────────────────────────────────────────────

class _ProviderGrid extends StatelessWidget {
  const _ProviderGrid({
    required this.config,
    required this.busy,
    required this.onConfigure,
    required this.onDeleteKey,
    required this.onActivate,
  });
  final AiConfig config;
  final bool busy;
  final ValueChanged<AiProvider> onConfigure;
  final ValueChanged<AiProvider> onDeleteKey;
  final void Function(AiProvider, bool) onActivate;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        // Lebar penuh: 4 kolom di layar lebar, 2 di tablet, 1 di HP.
        final cols = box.maxWidth >= 1100
            ? 4
            : box.maxWidth >= 560
            ? 2
            : 1;
        final w = (box.maxWidth - 12 * (cols - 1)) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final p in config.providers)
              SizedBox(
                width: w,
                child: _ProviderCard(
                  provider: p,
                  active: config.active == p.id,
                  busy: busy,
                  onConfigure: () => onConfigure(p),
                  onDeleteKey: () => onDeleteKey(p),
                  onActivate: (on) => onActivate(p, on),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.provider,
    required this.active,
    required this.busy,
    required this.onConfigure,
    required this.onDeleteKey,
    required this.onActivate,
  });
  final AiProvider provider;
  final bool active;
  final bool busy;
  final VoidCallback onConfigure;
  final VoidCallback onDeleteKey;
  final ValueChanged<bool> onActivate;

  @override
  Widget build(BuildContext context) {
    final p = provider;
    final (status, color) = active
        ? ('Aktif', AppColors.accent)
        : p.hasKey
        ? ('Siap dipakai', AppColors.secondary)
        : ('Belum diatur', AppColors.textSubtle);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh.withValues(alpha: active ? 0.6 : 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? AppColors.accent : AppColors.border,
          width: active ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: color.withValues(alpha: 0.15),
                child: Text(
                  p.name[0],
                  style: TextStyle(color: color, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  p.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              AdminPill(label: status, color: color),
            ],
          ),
          const SizedBox(height: 14),
          _Detail(label: 'Model', value: p.model),
          const SizedBox(height: 4),
          _Detail(
            label: 'API key',
            value: p.hasKey ? 'Tersimpan ${p.keyHint ?? ''}' : '—',
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : onConfigure,
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: Text(p.hasKey ? 'Ubah' : 'Atur API key'),
              ),
              if (active)
                TextButton(
                  onPressed: busy ? null : () => onActivate(false),
                  child: const Text('Nonaktifkan'),
                )
              else if (p.hasKey)
                FilledButton(
                  onPressed: busy ? null : () => onActivate(true),
                  child: const Text('Jadikan aktif'),
                ),
              if (p.hasKey)
                IconButton(
                  tooltip: 'Hapus API key',
                  onPressed: busy ? null : onDeleteKey,
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.danger,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 64,
          child: Text(
            label,
            style: const TextStyle(color: AppColors.textSubtle, fontSize: 13),
          ),
        ),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
        ),
      ],
    );
  }
}

/// Isi API key & model satu provider. Hasil: (key baru atau null, model).
class _ProviderDialog extends StatefulWidget {
  const _ProviderDialog({required this.provider});
  final AiProvider provider;

  @override
  State<_ProviderDialog> createState() => _ProviderDialogState();
}

class _ProviderDialogState extends State<_ProviderDialog> {
  final _key = TextEditingController();
  late final _model = TextEditingController(
    text: widget.provider.model == widget.provider.defaultModel
        ? ''
        : widget.provider.model,
  );
  bool _show = false;

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    return AlertDialog(
      title: Text('Atur ${p.name}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _key,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              autofocus: !p.hasKey,
              decoration: InputDecoration(
                labelText: 'API key',
                hintText: p.hasKey
                    ? 'Kosongkan untuk tetap memakai key ${p.keyHint}'
                    : 'Tempel API key ${p.name}',
                suffixIcon: IconButton(
                  tooltip: _show ? 'Sembunyikan' : 'Tampilkan',
                  icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _model,
              decoration: InputDecoration(
                labelText: 'Model (opsional)',
                hintText: p.defaultModel,
                helperText: 'Kosongkan untuk memakai ${p.defaultModel}',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            final key = _key.text.trim();
            Navigator.pop(context, (key.isEmpty ? null : key, _model.text));
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

// ── Mix katalog ───────────────────────────────────────────────────────────────

class _CatalogPanel extends StatelessWidget {
  const _CatalogPanel({
    required this.config,
    required this.busy,
    required this.onAnalyze,
  });
  final AiConfig config;
  final bool busy;
  final VoidCallback onAnalyze;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (config.status) {
      'running' => ('Sedang menganalisis…', AppColors.accent),
      'done' => ('Selesai', AppColors.accent),
      'error' => ('Gagal', AppColors.danger),
      _ => ('Belum pernah dijalankan', AppColors.textSubtle),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (config.active == null) ...[
          const _Notice('Jadikan satu provider aktif dulu untuk menganalisis.'),
          const SizedBox(height: 16),
        ],
        Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: config.active == null || config.running || busy
                  ? null
                  : onAnalyze,
              icon: config.running
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.play_arrow_rounded),
              label: const Text('Analisis sekarang'),
            ),
            AdminPill(label: label, color: color),
          ],
        ),
        if (config.message != null) ...[
          const SizedBox(height: 10),
          Text(
            config.message!,
            style: TextStyle(
              color: config.status == 'error'
                  ? AppColors.danger
                  : AppColors.textMuted,
            ),
          ),
        ],
        if (config.mixes.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            '${config.mixes.length} mix tersimpan',
            style: const TextStyle(
              color: AppColors.textMuted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in config.mixes)
                Chip(
                  avatar: const Icon(Icons.queue_music_rounded, size: 16),
                  label: Text('${m.name} · ${m.songCount}'),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ── Personalisasi per user ───────────────────────────────────────────────────

class _PersonalPanel extends ConsumerWidget {
  const _PersonalPanel({
    required this.config,
    required this.busy,
    required this.onSchedule,
    required this.onAnalyze,
  });
  final AiConfig config;
  final bool busy;
  final ValueChanged<int> onSchedule;
  final ValueChanged<AiUserStatus> onAnalyze;

  static const _intervals = {
    0: 'Mati',
    6: '6 jam',
    12: '12 jam',
    24: 'Harian',
    72: '3 hari',
    168: 'Mingguan',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(aiUsersProvider);
    final hours = config.autoHours;
    final noProvider = config.active == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (noProvider) ...[
          const _Notice(
            'Jadikan satu provider aktif dulu untuk personalisasi.',
          ),
          const SizedBox(height: 16),
        ],
        const Text(
          'Analisis otomatis',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'Hanya user aktif (memutar lagu dalam 24 jam terakhir) yang memutar '
          'lagu baru sejak analisis terakhirnya yang dianalisis ulang, supaya '
          'hemat biaya API. User yang lama tidak aktif ikut lagi begitu kembali '
          'memutar lagu.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in {
              ..._intervals,
              if (!_intervals.containsKey(hours)) hours: '$hours jam',
            }.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: e.key == hours,
                onSelected: busy || noProvider || e.key == hours
                    ? null
                    : (_) => onSchedule(e.key),
              ),
          ],
        ),
        const SizedBox(height: 24),
        const Text('User', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        switch (users) {
          AsyncValue(:final valueOrNull?) when valueOrNull.isEmpty =>
            const Text(
              'Belum ada user.',
              style: TextStyle(color: AppColors.textMuted),
            ),
          AsyncValue(:final valueOrNull?) => Container(
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                for (final (i, u) in valueOrNull.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  _UserRow(
                    user: u,
                    enabled: !busy && !noProvider,
                    onAnalyze: () => onAnalyze(u),
                  ),
                ],
              ],
            ),
          ),
          AsyncValue(:final error?) => AdminErrorRetry(
            message: error.toString().replaceAll('Exception: ', ''),
            onRetry: () => ref.invalidate(aiUsersProvider),
          ),
          _ => const LinearProgressIndicator(),
        },
      ],
    );
  }
}

class _UserRow extends StatelessWidget {
  const _UserRow({
    required this.user,
    required this.enabled,
    required this.onAnalyze,
  });
  final AiUserStatus user;
  final bool enabled;
  final VoidCallback onAnalyze;

  static String _when(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.day)}/${two(t.month)}/${t.year} '
        '${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final u = user;
    final (label, color) = switch (u.state) {
      'running' => ('Menganalisis…', AppColors.accent),
      'done' => ('Selesai', AppColors.accent),
      'error' => ('Gagal', AppColors.danger),
      _ => ('Belum dianalisis', AppColors.textSubtle),
    };
    final detail = [
      '${u.plays} putar',
      if (u.analyzedAt != null) 'terakhir ${_when(u.analyzedAt!)}',
      if (u.message != null) u.message!,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: AppColors.surfaceHigh,
            child: Text(
              u.username.isEmpty ? '?' : u.username[0].toUpperCase(),
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.text,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      u.username,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    AdminPill(label: label, color: color),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: u.state == 'error'
                        ? AppColors.danger
                        : AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          u.running
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : TextButton(
                  onPressed: enabled ? onAnalyze : null,
                  child: const Text('Analisis'),
                ),
        ],
      ),
    );
  }
}
