import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/core/web_files/web_files.dart';

void main() {
  test('opfs path helpers round-trip', () {
    final p = opfsPath('music', 'a b.mp3');
    expect(p, 'opfs:music/a b.mp3');
    expect(isOpfsPath(p), isTrue);
    expect(isOpfsPath('/sdcard/a.mp3'), isFalse);
    expect(splitOpfsPath(p), ('music', 'a b.mp3'));
  });

  test('non-web stub lists nothing', () async {
    expect(await listWebFiles('music'), isEmpty);
  });
}
