import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Field ala dropdown: ketuk → dialog berisi kotak cari dan daftar [options].
/// Bila teks yang dicari belum ada, muncul pilihan "Buat baru" (jika [allowCreate]).
class SearchSelectField extends StatelessWidget {
  const SearchSelectField({
    super.key,
    required this.label,
    required this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
    this.allowCreate = true,
    this.clearable = false,
    this.loading = false,
    this.helperText,
  });

  final String label;
  final IconData icon;
  final String? value;
  final List<String> options;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  final bool allowCreate;

  /// Tampilkan tombol hapus pilihan (untuk field opsional).
  final bool clearable;
  final bool loading;
  final String? helperText;

  Future<void> _open(BuildContext context) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => _SearchDialog(
        title: label,
        options: options,
        initial: value ?? '',
        allowCreate: allowCreate,
        loading: loading,
      ),
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final has = value != null && value!.isNotEmpty;
    return InkWell(
      onTap: enabled ? () => _open(context) : null,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        isEmpty: !has,
        decoration: InputDecoration(
          labelText: label,
          helperText: helperText,
          enabled: enabled,
          prefixIcon: Icon(icon),
          suffixIcon: has && clearable && enabled
              ? IconButton(
                  tooltip: 'Kosongkan',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => onChanged(null),
                )
              : const Icon(Icons.arrow_drop_down_rounded),
        ),
        child: has
            ? Text(value!, maxLines: 1, overflow: TextOverflow.ellipsis)
            : null,
      ),
    );
  }
}

class _SearchDialog extends StatefulWidget {
  const _SearchDialog({
    required this.title,
    required this.options,
    required this.initial,
    required this.allowCreate,
    required this.loading,
  });

  final String title;
  final List<String> options;
  final String initial;
  final bool allowCreate;
  final bool loading;

  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  late final _query = TextEditingController();
  String get _q => _query.text.trim();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final matches = widget.options
        .where((o) => o.toLowerCase().contains(q))
        .toList();
    final exact = widget.options.any((o) => o.toLowerCase() == q);
    final canCreate = widget.allowCreate && _q.isNotEmpty && !exact;
    void pick(String v) => Navigator.pop(context, v);

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                controller: _query,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) {
                  if (matches.length == 1 && !canCreate) {
                    pick(matches.single);
                  } else if (canCreate) {
                    pick(_q);
                  }
                },
                decoration: InputDecoration(
                  // "Genre (opsional)" → "Cari genre…".
                  hintText:
                      'Cari ${widget.title.split(' (').first.toLowerCase()}…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  if (canCreate)
                    ListTile(
                      leading: const Icon(
                        Icons.add_circle_outline_rounded,
                        color: AppColors.accent,
                      ),
                      title: Text('Buat baru: "$_q"'),
                      onTap: () => pick(_q),
                    ),
                  if (widget.loading)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  for (final o in matches)
                    ListTile(
                      title: Text(o),
                      trailing: o == widget.initial
                          ? const Icon(
                              Icons.check_rounded,
                              color: AppColors.accent,
                            )
                          : null,
                      onTap: () => pick(o),
                    ),
                  if (!widget.loading && matches.isEmpty && !canCreate)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Belum ada data. Ketik untuk membuat baru.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
