import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';

/// Cover lagu/album: URL jaringan, file lokal (override pengguna), atau ikon cadangan.
class SongCover extends StatelessWidget {
  const SongCover({
    super.key,
    this.url,
    this.path,
    this.size,
    this.radius = 8,
    this.icon = Icons.music_note_rounded,
  });

  final String? url;
  final String? path;
  final double? size;
  final double radius;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final fallback = LayoutBuilder(
      builder: (_, c) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.surfaceHigh, AppColors.surface],
          ),
        ),
        child: Center(
          child: Icon(
            icon,
            color: AppColors.textSubtle,
            size: (c.biggest.shortestSide * 0.4).clamp(16, 96),
          ),
        ),
      ),
    );
    Widget image = fallback;
    if (url != null) {
      image = Image.network(
        url!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (!kIsWeb && path != null && File(path!).existsSync()) {
      image = Image.file(File(path!), fit: BoxFit.cover);
    }
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: image,
      ),
    );
  }
}
