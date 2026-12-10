import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../providers/auth_providers.dart';

/// Field password dengan tombol tampil/sembunyikan.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.label = 'Password',
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: _hidden,
      onSubmitted: widget.onSubmitted,
      autofillHints: const [AutofillHints.password],
      style: const TextStyle(color: AppColors.text),
      decoration: InputDecoration(
        labelText: widget.label,
        suffixIcon: IconButton(
          tooltip: _hidden ? 'Tampilkan password' : 'Sembunyikan password',
          icon: Icon(
            _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
          onPressed: () => setState(() => _hidden = !_hidden),
        ),
      ),
    );
  }
}

/// Gambar captcha + tombol ganti gambar + kolom jawaban.
class CaptchaField extends ConsumerWidget {
  const CaptchaField({super.key, required this.controller, this.onSubmitted});

  final TextEditingController controller;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final captcha = ref.watch(captchaProvider);
    void refresh() {
      controller.clear();
      ref.invalidate(captchaProvider);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 56,
                  color: AppColors.surfaceHigh,
                  alignment: Alignment.center,
                  child: captcha.when(
                    data: (c) => Image.memory(
                      c.image,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      semanticLabel: 'Gambar captcha',
                    ),
                    loading: () => const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    error: (_, _) => const Text(
                      'Captcha gagal dimuat',
                      style: TextStyle(color: AppColors.danger, fontSize: 12),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.outlined(
              tooltip: 'Ganti gambar',
              onPressed: refresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: controller,
          onSubmitted: onSubmitted,
          textCapitalization: TextCapitalization.characters,
          style: const TextStyle(color: AppColors.text, letterSpacing: 2),
          decoration: const InputDecoration(
            labelText: 'Kode captcha',
            hintText: 'Ketik 5 karakter pada gambar',
            prefixIcon: Icon(Icons.shield_outlined),
          ),
        ),
      ],
    );
  }
}
