import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../providers/admin_providers.dart';
import '../widgets/admin_common.dart';
import '../widgets/ai_settings_card.dart';

/// Halaman admin **Pengaturan**: pendaftaran akun dan analisis AI.
class AdminSettingsPage extends StatelessWidget {
  const AdminSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: const Text(
          'Pengaturan',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
      body: const _SettingsTab(),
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
    // Lebar dibatasi supaya baris teks & isian tetap nyaman dibaca di layar lebar.
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SettingsSection(
              icon: Icons.how_to_reg_outlined,
              title: 'Pendaftaran akun',
              subtitle:
                  'Bila aktif, tombol "Sign up for free" muncul di halaman '
                  'login dan siapa pun bisa membuat akun. Bila nonaktif, hanya '
                  'admin yang bisa menambah user.',
              trailing: Switch(
                value: open.valueOrNull ?? false,
                onChanged: open.isLoading || _saving ? null : _setRegistration,
              ),
            ),
            const SizedBox(height: 16),
            const AiSettingsSections(),
          ],
        ),
      ),
    );
  }
}
