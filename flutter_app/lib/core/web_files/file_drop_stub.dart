// coverage:ignore-file
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';

/// Non-web: tidak ada drag & drop file dari OS; tampilkan [builder] apa adanya.
class FileDropZone extends StatelessWidget {
  const FileDropZone({
    super.key,
    required this.onDrop,
    required this.builder,
    this.enabled = true,
  });

  final ValueChanged<List<PlatformFile>> onDrop;
  final Widget Function(BuildContext context, bool hovering) builder;
  final bool enabled;

  @override
  Widget build(BuildContext context) => builder(context, false);
}
