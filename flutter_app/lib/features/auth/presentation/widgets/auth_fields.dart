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

/// Captcha: kotak gambar 16:5 (gambar memenuhi kotak) + tombol muat ulang,
/// lalu kolom jawaban di bawahnya.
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
        const Text.rich(
          TextSpan(
            text: 'Captcha ',
            children: [
              TextSpan(
                text: '*',
                style: TextStyle(color: AppColors.danger),
              ),
            ],
          ),
          style: TextStyle(
            color: AppColors.text,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: AspectRatio(
                aspectRatio: 16 / 5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: captcha.when(
                      skipLoadingOnRefresh: false,
                      data: (c) => Image.memory(
                        c.image,
                        fit: BoxFit.cover,
                        width: double.infinity,
                        height: double.infinity,
                        gaplessPlayback: true,
                        semanticLabel: 'Gambar captcha',
                      ),
                      loading: () => const ColoredBox(
                        color: AppColors.surface,
                        child: SizedBox.expand(),
                      ),
                      error: (_, _) => const Center(
                        child: Text(
                          'Captcha gagal dimuat',
                          style: TextStyle(
                            color: AppColors.danger,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Muat ulang captcha',
              style: IconButton.styleFrom(
                fixedSize: const Size.square(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: captcha.isLoading ? null : refresh,
              icon: captcha.isLoading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          onSubmitted: onSubmitted,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          style: const TextStyle(color: AppColors.text, letterSpacing: 2),
          decoration: const InputDecoration(
            hintText: 'Masukkan kode captcha',
            prefixIcon: Icon(Icons.verified_user_outlined),
          ),
        ),
      ],
    );
  }
}
