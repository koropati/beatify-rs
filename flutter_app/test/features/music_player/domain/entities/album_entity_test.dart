import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/features/music_player/domain/entities/album_entity.dart';

void main() {
  test('isSupportedAudio', () {
    expect(isSupportedAudio('a.mp3'), isTrue);
    expect(isSupportedAudio('B.OPUS'), isTrue);
    expect(isSupportedAudio('c.wav'), isFalse);
    expect(isSupportedAudio('.opus'), isFalse);
    expect(isSupportedAudio('opus'), isFalse);
  });

  test('titleFromFileName', () {
    expect(titleFromFileName('03 - My_Song.opus'), 'My Song');
    expect(titleFromFileName('1. Intro.mp3'), 'Intro');
    expect(titleFromFileName('12 Track.mp3'), 'Track');
    expect(titleFromFileName('1999 Song.mp3'), '1999 Song');
    expect(titleFromFileName('Plain.mp3'), 'Plain');
    expect(titleFromFileName('07.mp3'), '07');
    expect(titleFromFileName('noext'), 'noext');
  });
}
