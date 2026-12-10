// coverage:ignore-file
// Event drag & drop browser; diuji manual di browser.
import 'dart:js_interop';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

/// Area yang menerima file yang diseret dari komputer. Event didengar di
/// `window` (Flutter menggambar di canvas), lalu posisi kursor dicocokkan
/// dengan kotak widget ini. Selama widget tampil, file yang dilepas di luar
/// area diabaikan (browser tidak membuka file itu di tab).
class FileDropZone extends StatefulWidget {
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
  State<FileDropZone> createState() => _FileDropZoneState();
}

class _FileDropZoneState extends State<FileDropZone> {
  bool _hovering = false;
  late final JSFunction _onOver = _over.toJS;
  late final JSFunction _onLeave = _leave.toJS;
  late final JSFunction _onDrop = _drop.toJS;

  @override
  void initState() {
    super.initState();
    web.window.addEventListener('dragover', _onOver);
    web.window.addEventListener('dragleave', _onLeave);
    web.window.addEventListener('drop', _onDrop);
  }

  @override
  void dispose() {
    web.window.removeEventListener('dragover', _onOver);
    web.window.removeEventListener('dragleave', _onLeave);
    web.window.removeEventListener('drop', _onDrop);
    super.dispose();
  }

  bool _inside(web.DragEvent e) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return false;
    final local = box.globalToLocal(
      Offset(e.clientX.toDouble(), e.clientY.toDouble()),
    );
    return (Offset.zero & box.size).contains(local);
  }

  void _setHover(bool v) {
    if (mounted && v != _hovering) setState(() => _hovering = v);
  }

  void _over(web.DragEvent e) {
    e.preventDefault();
    final inside = widget.enabled && _inside(e);
    e.dataTransfer?.dropEffect = inside ? 'copy' : 'none';
    _setHover(inside);
  }

  void _leave(web.DragEvent e) {
    // relatedTarget null = kursor keluar dari jendela browser.
    if (e.relatedTarget == null) _setHover(false);
  }

  void _drop(web.DragEvent e) {
    e.preventDefault();
    _setHover(false);
    final files = e.dataTransfer?.files;
    if (widget.enabled && files != null && _inside(e)) _read(files);
  }

  Future<void> _read(web.FileList files) async {
    final picked = <PlatformFile>[];
    for (var i = 0; i < files.length; i++) {
      final f = files.item(i)!;
      final buffer = await f.arrayBuffer().toDart;
      picked.add(
        PlatformFile(
          name: f.name,
          size: f.size,
          bytes: buffer.toDart.asUint8List(),
        ),
      );
    }
    if (mounted && picked.isNotEmpty) widget.onDrop(picked);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _hovering);
}
