import 'package:flutter/widgets.dart';

/// Batasi lebar konten dan taruh di tengah. Di HP tidak berpengaruh; di web/desktop
/// mencegah form dan daftar melebar selebar layar.
class MaxWidth extends StatelessWidget {
  final double width;
  final Widget child;

  const MaxWidth({super.key, required this.width, required this.child});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: child,
      ),
    );
  }
}
