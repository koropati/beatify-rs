import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../music_player/presentation/providers/music_providers.dart';
import '../../domain/entities/ai_config_entity.dart';
import '../providers/admin_providers.dart';

/// Pengaturan AI di tab Pengaturan admin: API key & model per provider, provider
/// aktif, analisis katalog (mix & genre), dan personalisasi per user (manual
/// per user atau terjadwal).
class AiSettingsCard extends ConsumerStatefulWidget {
  const AiSettingsCard({super.key});

  @override
  ConsumerState<AiSettingsCard> createState() => _AiSettingsCardState();
}

class _AiSettingsCardState extends ConsumerState<AiSettingsCard> {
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

  Future<void> _update(
    String provider, {
    String? apiKey,
    String? model,
    bool? active,
    required String done,
  }) async {
    setState(() => _busy = true);
    final result = await ref
        .read(adminRepositoryProvider)
        .updateAi(provider, apiKey: apiKey, model: model, active: active);
    if (!mounted) return;
    setState(() => _busy = false);
    result.fold((e) => _toast(e.toString(), error: true), (_) {
      ref.invalidate(aiConfigProvider);
      _toast(done);
    });
  }

  Future<void> _analyze() async {
    setState(() => _busy = true);
    final result = await ref.read(adminRepositoryProvider).runAiAnalysis();
    if (!mounted) return;
    setState(() => _busy = false);
    result.fold((e) => _toast(e.toString(), error: true), (_) {
      ref.invalidate(aiConfigProvider);
      _toast('Analisis dimulai. Ini bisa memakan beberapa menit.');
    });
  }

  Future<void> _schedule(int hours) async {
    setState(() => _busy = true);
    final result = await ref.read(adminRepositoryProvider).setAiSchedule(hours);
    if (!mounted) return;
    setState(() => _busy = false);
    result.fold((e) => _toast(e.toString(), error: true), (_) {
      ref.invalidate(aiConfigProvider);
      _toast(hours == 0 ? 'Jadwal otomatis dimatikan' : 'Jadwal disimpan');
    });
  }

  Future<void> _analyzeUser(AiUserStatus u) async {
    setState(() => _busy = true);
    final result = await ref.read(adminRepositoryProvider).analyzeUser(u.id);
    if (!mounted) return;
    setState(() => _busy = false);
    result.fold((e) => _toast(e.toString(), error: true), (_) {
      ref.invalidate(aiUsersProvider);
      _toast('Analisis ${u.username} dimulai');
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(aiConfigProvider, (_, _) => _syncPolling());
    ref.listen(aiUsersProvider, (_, _) => _syncPolling());
    final config = ref.watch(aiConfigProvider);
    final c = config.valueOrNull;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.auto_awesome_outlined),
                SizedBox(width: 12),
                Text(
                  'Analisis AI',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'AI mengelompokkan lagu menjadi mix (per penyanyi termasuk '
              'band lainnya, genre, campuran genre, tema & mood) dan melengkapi '
              'genre lagu yang masih kosong. Mix tampil di beranda semua user.',
              style: TextStyle(color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            if (config.hasError && c == null)
              Text(
                config.error.toString().replaceAll('Exception: ', ''),
                style: const TextStyle(color: AppColors.danger),
              )
            else if (c == null)
              const Center(child: CircularProgressIndicator())
            else ...[
              _StatusRow(config: c, busy: _busy, onAnalyze: _analyze),
              if (c.mixes.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final m in c.mixes)
                      Chip(label: Text('${m.name} · ${m.songCount}')),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                'Provider',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              for (final p in c.providers)
                _ProviderTile(
                  key: ValueKey(p.id),
                  provider: p,
                  active: c.active == p.id,
                  busy: _busy,
                  onSave: (key, model) => _update(
                    p.id,
                    apiKey: key,
                    model: model,
                    done: '${p.name} disimpan',
                  ),
                  onDeleteKey: () =>
                      _update(p.id, apiKey: '', done: 'API key dihapus'),
                  onActivate: (on) => _update(
                    p.id,
                    active: on,
                    done: on ? '${p.name} aktif' : 'AI dinonaktifkan',
                  ),
                ),
              const Divider(height: 32),
              _PersonalSection(
                config: c,
                busy: _busy,
                onSchedule: _schedule,
                onAnalyze: _analyzeUser,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({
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
      _ => ('Belum pernah dijalankan', AppColors.textMuted),
    };
    return Wrap(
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
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              config.active == null ? 'Pilih provider aktif dulu' : label,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
            if (config.message != null)
              Text(
                config.message!,
                style: const TextStyle(color: AppColors.textMuted),
              ),
          ],
        ),
      ],
    );
  }
}

class _ProviderTile extends StatefulWidget {
  const _ProviderTile({
    super.key,
    required this.provider,
    required this.active,
    required this.busy,
    required this.onSave,
    required this.onDeleteKey,
    required this.onActivate,
  });
  final AiProvider provider;
  final bool active;
  final bool busy;

  /// (api key baru atau null bila tidak diubah, model).
  final void Function(String? key, String model) onSave;
  final VoidCallback onDeleteKey;
  final ValueChanged<bool> onActivate;

  @override
  State<_ProviderTile> createState() => _ProviderTileState();
}

class _ProviderTileState extends State<_ProviderTile> {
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
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      leading: Icon(
        widget.active ? Icons.check_circle_rounded : Icons.circle_outlined,
        color: widget.active ? AppColors.accent : AppColors.textMuted,
      ),
      title: Text(p.name),
      subtitle: Text(
        p.hasKey
            ? 'API key ${p.keyHint ?? ''} · ${p.model}'
            : 'Belum ada API key',
        style: const TextStyle(color: AppColors.textMuted),
      ),
      childrenPadding: const EdgeInsets.only(bottom: 16),
      children: [
        TextField(
          controller: _key,
          obscureText: !_show,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'API key',
            hintText: p.hasKey
                ? 'Tersimpan (${p.keyHint}); isi untuk mengganti'
                : 'Tempel API key ${p.name}',
            suffixIcon: IconButton(
              tooltip: _show ? 'Sembunyikan' : 'Tampilkan',
              icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _show = !_show),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _model,
          decoration: InputDecoration(
            labelText: 'Model (opsional)',
            hintText: 'Default: ${p.defaultModel}',
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: widget.busy
                  ? null
                  : () {
                      final key = _key.text.trim();
                      widget.onSave(key.isEmpty ? null : key, _model.text);
                      _key.clear();
                    },
              child: const Text('Simpan'),
            ),
            if (widget.active)
              OutlinedButton(
                onPressed: widget.busy ? null : () => widget.onActivate(false),
                child: const Text('Nonaktifkan'),
              )
            else
              OutlinedButton(
                onPressed: widget.busy || !p.hasKey
                    ? null
                    : () => widget.onActivate(true),
                child: const Text('Jadikan aktif'),
              ),
            if (p.hasKey)
              TextButton(
                onPressed: widget.busy ? null : widget.onDeleteKey,
                child: const Text(
                  'Hapus key',
                  style: TextStyle(color: AppColors.danger),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Personalisasi per user: jadwal otomatis + daftar user dengan tombol analisis.
class _PersonalSection extends ConsumerWidget {
  const _PersonalSection({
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
    6: 'Tiap 6 jam',
    12: 'Tiap 12 jam',
    24: 'Tiap hari',
    72: 'Tiap 3 hari',
    168: 'Tiap minggu',
  };

  static String _when(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(aiUsersProvider);
    final hours = config.autoHours;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Personalisasi per user',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'AI membaca riwayat dengar user (sering diputar, disukai, baru '
          'diputar) lalu memilih rekomendasi dan mix pribadi. Hasilnya '
          'digabung dengan rekomendasi statistik di beranda user tersebut.',
          style: TextStyle(color: AppColors.textMuted),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          key: ValueKey(hours),
          initialValue: _intervals.containsKey(hours) ? hours : null,
          decoration: const InputDecoration(
            labelText: 'Analisis otomatis',
            helperText:
                'Hanya untuk user yang memutar lagu baru sejak analisis '
                'terakhirnya',
          ),
          items: [
            for (final e in _intervals.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
            if (!_intervals.containsKey(hours))
              DropdownMenuItem(value: hours, child: Text('Tiap $hours jam')),
          ],
          onChanged: busy || config.active == null
              ? null
              : (v) {
                  if (v != null && v != hours) onSchedule(v);
                },
        ),
        const SizedBox(height: 8),
        switch (users) {
          AsyncValue(:final valueOrNull?) => ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('User (${valueOrNull.length})'),
            children: [
              for (final u in valueOrNull)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(u.username),
                  subtitle: Text(
                    [
                      '${u.plays} putar',
                      switch (u.state) {
                        'running' => 'sedang dianalisis…',
                        'error' => 'gagal: ${u.message ?? ''}',
                        _ when u.analyzedAt != null =>
                          'terakhir ${_when(u.analyzedAt!)}'
                              '${u.message == null ? '' : ' · ${u.message}'}',
                        _ => 'belum dianalisis',
                      },
                    ].join(' · '),
                    style: TextStyle(
                      color: u.state == 'error'
                          ? AppColors.danger
                          : AppColors.textMuted,
                    ),
                  ),
                  trailing: u.running
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : TextButton(
                          onPressed: busy || config.active == null
                              ? null
                              : () => onAnalyze(u),
                          child: const Text('Analisis'),
                        ),
                ),
            ],
          ),
          AsyncValue(:final error?) => Text(
            error.toString().replaceAll('Exception: ', ''),
            style: const TextStyle(color: AppColors.danger),
          ),
          _ => const LinearProgressIndicator(),
        },
      ],
    );
  }
}
