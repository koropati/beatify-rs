import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Kerangka halaman auth. HP: form satu kolom. Layar lebar: panel brand di kiri,
/// form di kanan (lebar form dibatasi agar tetap nyaman dibaca).
class AuthShell extends StatelessWidget {
  const AuthShell({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final form = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: child,
      ),
    );
    if (MediaQuery.sizeOf(context).width < Breakpoints.rail) return form;
    return Row(
      children: [
        Expanded(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppColors.accentDeep,
                  AppColors.surfaceHigh,
                  AppColors.background,
                ],
                stops: [0, 0.55, 1],
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(48),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const ClipOval(
                    child: Image(
                      image: AssetImage('assets/images/logo_round.png'),
                      width: 72,
                      height: 72,
                    ),
                  ),
                  const SizedBox(height: 32),
                  Text(
                    'Musik dan bacaanmu,\ndi satu tempat.',
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      height: 1.15,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Putar lagu online & lokal, susun playlist, dan unggah album sendiri.',
                    style: TextStyle(fontSize: 16, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: Center(child: SingleChildScrollView(child: form)),
        ),
      ],
    );
  }
}
