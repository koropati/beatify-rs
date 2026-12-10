// File lokal versi web: file yang dipilih pengguna disalin ke Origin Private File
// System (OPFS) browser agar tetap tersedia saat aplikasi dibuka lagi. Path-nya
// disimpan sebagai `opfs:<folder>/<nama>` di kolom yang di HP berisi path file.
export 'web_files_stub.dart' if (dart.library.js_interop) 'web_files_web.dart';

const opfsScheme = 'opfs:';

String opfsPath(String dir, String name) => '$opfsScheme$dir/$name';

bool isOpfsPath(String path) => path.startsWith(opfsScheme);

/// `opfs:music/a.mp3` → (`music`, `a.mp3`).
(String, String) splitOpfsPath(String path) {
  final rest = path.substring(opfsScheme.length);
  final slash = rest.indexOf('/');
  return (rest.substring(0, slash), rest.substring(slash + 1));
}
