// coverage:ignore-file
// Non-web: tidak dipakai (HP membaca file perangkat langsung).
import 'dart:typed_data';

typedef WebFile = ({String name, int size});

Future<List<String>> importWebFiles(
  String dir, {
  required List<String> extensions,
  bool folder = false,
}) => throw UnsupportedError('web only');

Future<List<WebFile>> listWebFiles(String dir) async => const [];

Future<String> webFileUrl(String dir, String name) =>
    throw UnsupportedError('web only');

Future<Uint8List> readWebFile(String dir, String name) =>
    throw UnsupportedError('web only');

Future<void> deleteWebFile(String dir, String name) async {}
