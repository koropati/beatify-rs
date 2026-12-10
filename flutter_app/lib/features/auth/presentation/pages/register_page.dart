import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/auth_providers.dart';
import '../widgets/auth_fields.dart';
import '../../../../core/widgets/auth_shell.dart';
import '../../../../core/theme/app_theme.dart';

class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});

  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _emailController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _captchaController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _captchaController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    ref.listen(authStateProvider, (_, next) {
      if (next.hasError) {
        _captchaController.clear();
        ref.invalidate(captchaProvider);
      }
    });

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: AuthShell(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                Center(
                  child: ClipOval(
                    child: Image.asset(
                      'assets/images/logo_round.png',
                      height: 60,
                      width: 60,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Sign up for free',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'to start listening on Beatify.',
                  style: TextStyle(fontSize: 14, color: AppColors.textMuted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 36),
                const _SectionLabel(text: "What's your email?"),
                const SizedBox(height: 8),
                _SpotifyTextField(
                  controller: _emailController,
                  label: 'Email address',
                  keyboardType: TextInputType.emailAddress,
                ),
                const SizedBox(height: 20),
                const _SectionLabel(text: 'Create a username'),
                const SizedBox(height: 8),
                _SpotifyTextField(
                  controller: _usernameController,
                  label: 'Username',
                ),
                const SizedBox(height: 20),
                const _SectionLabel(text: 'Create a password'),
                const SizedBox(height: 8),
                PasswordField(controller: _passwordController),
                const SizedBox(height: 20),
                const _SectionLabel(text: 'Verifikasi'),
                const SizedBox(height: 8),
                CaptchaField(controller: _captchaController),
                const SizedBox(height: 8),
                if (authState.hasError)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, bottom: 4),
                    child: Text(
                      authState.error.toString().replaceAll('Exception: ', ''),
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                const SizedBox(height: 32),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: authState.isLoading
                      ? null
                      : () {
                          final captcha = ref.read(captchaProvider).valueOrNull;
                          if (captcha == null) return;
                          final navigator = Navigator.of(context);
                          ref
                              .read(authStateProvider.notifier)
                              .register(
                                _usernameController.text.trim(),
                                _emailController.text.trim(),
                                _passwordController.text,
                                captchaId: captcha.id,
                                captchaAnswer: _captchaController.text.trim(),
                              )
                              .then((_) {
                                if (!mounted) return;
                                if (!ref.read(authStateProvider).hasError) {
                                  navigator.pop();
                                }
                              });
                        },
                  child: authState.isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            color: Colors.black,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Create Account',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _SpotifyTextField extends StatelessWidget {
  const _SpotifyTextField({
    required this.controller,
    required this.label,
    this.keyboardType,
  });

  final TextEditingController controller;
  final String label;
  final TextInputType? keyboardType;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: AppColors.textMuted),
      ),
    );
  }
}
