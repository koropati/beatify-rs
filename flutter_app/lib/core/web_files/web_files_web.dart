// coverage:ignore-file
// API browser (OPFS + <input type=file>); diuji manual di browser.
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

typedef WebFile = ({String name, int size});

Future<web.FileSystemDirectoryHandle> _dir(String name) async {
  final root = await web.window.navigator.storage.getDirectory().toDart;
  return root
      .getDirectoryHandle(name, web.FileSystemGetDirectoryOptions(create: true))
      .toDart;
}

/// Buka pemilih file (atau folder), salin file berekstensi [extensions] ke folder
/// OPFS [dir]. Mengembalikan nama file yang disalin (kosong bila dibatalkan).
Future<List<String>> importWebFiles(
  String dir, {
  required List<String> extensions,
  bool folder = false,
}) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..multiple = true
    ..style.display = 'none';
  if (folder) {
    input.webkitdirectory = true;
  } else {
    input.accept = extensions.map((e) => '.$e').join(',');
  }
  final picked = Completer<web.FileList?>();
  input.addEventListener(
    'change',
    ((web.Event _) => picked.complete(input.files)).toJS,
  );
  input.addEventListener(
    'cancel',
    ((web.Event _) => picked.complete(null)).toJS,
  );
  web.document.body!.append(input);
  input.click();
  final files = await picked.future;
  input.remove();
  if (files == null) return const [];

  final target = await _dir(dir);
  final saved = <String>[];
  for (var i = 0; i < files.length; i++) {
    final file = files.item(i)!;
    final dot = file.name.lastIndexOf('.');
    final ext = dot < 0 ? '' : file.name.substring(dot + 1).toLowerCase();
    if (!extensions.contains(ext)) continue;
    final handle = await target
        .getFileHandle(file.name, web.FileSystemGetFileOptions(create: true))
        .toDart;
    final stream = await handle.createWritable().toDart;
    await stream.callMethod<JSPromise>('write'.toJS, file).toDart;
    await stream.callMethod<JSPromise>('close'.toJS).toDart;
    _urls.remove('$dir/${file.name}');
    saved.add(file.name);
  }
  return saved;
}

Future<List<WebFile>> listWebFiles(String dir) async {
  final handle = await _dir(dir);
  final iter = handle.callMethod<JSObject>('values'.toJS);
  final out = <WebFile>[];
  while (true) {
    final step = await iter.callMethod<JSPromise<JSObject>>('next'.toJS).toDart;
    if ((step['done'] as JSBoolean).toDart) break;
    final entry = step['value'] as web.FileSystemHandle;
    if (entry.kind != 'file') continue;
    final file = await (entry as web.FileSystemFileHandle).getFile().toDart;
    out.add((name: file.name, size: file.size));
  }
  out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
}

Future<web.File> _file(String dir, String name) async {
  final handle = await (await _dir(dir)).getFileHandle(name).toDart;
  return handle.getFile().toDart;
}

// Satu object URL per file selama sesi (tidak dibuat ulang tiap kali diputar).
final _urls = <String, String>{};

Future<String> webFileUrl(String dir, String name) async =>
    _urls['$dir/$name'] ??= web.URL.createObjectURL(await _file(dir, name));

Future<Uint8List> readWebFile(String dir, String name) async {
  final buf = await (await _file(dir, name)).arrayBuffer().toDart;
  return buf.toDart.asUint8List();
}

Future<void> deleteWebFile(String dir, String name) async {
  await (await _dir(dir)).removeEntry(name).toDart;
  final url = _urls.remove('$dir/$name');
  if (url != null) web.URL.revokeObjectURL(url);
}
