import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/features/admin/domain/entities/ai_config_entity.dart';
import 'package:flutter_app/features/music_player/domain/entities/song_entity.dart';

void main() {
  test('AiConfig.fromJson parses providers, mixes, and status', () {
    final c = AiConfig.fromJson({
      'active': 'openai',
      'status': 'running',
      'message': 'm',
      'providers': [
        {
          'id': 'openai',
          'name': 'OpenAI',
          'has_key': true,
          'key_hint': '…1234',
          'model': 'gpt-x',
          'default_model': 'gpt-5-mini',
        },
      ],
      'mixes': [
        {'name': 'Mix Indie', 'song_count': 3},
      ],
    });
    expect(c.active, 'openai');
    expect(c.running, true);
    expect(c.message, 'm');
    final p = c.providers.single;
    expect(
      [p.id, p.name, p.hasKey, p.keyHint, p.model, p.defaultModel],
      ['openai', 'OpenAI', true, '…1234', 'gpt-x', 'gpt-5-mini'],
    );
    expect([c.mixes.single.name, c.mixes.single.songCount], ['Mix Indie', 3]);
  });

  test('AiConfig.fromJson defaults for missing fields', () {
    final c = AiConfig.fromJson({
      'providers': [
        {'id': 'gemini', 'name': 'Gemini'},
      ],
      'mixes': [
        {'name': 'Mix X'},
      ],
    });
    expect(c.status, 'idle');
    expect(c.running, false);
    expect(c.active, isNull);
    final p = c.providers.single;
    expect(
      [p.hasKey, p.keyHint, p.model, p.defaultModel],
      [false, null, '', ''],
    );
    expect(c.mixes.single.songCount, 0);
    expect(AiConfig.fromJson({}).providers, isEmpty);
  });

  test('SongEntity.genres splits comma-separated genres', () {
    SongEntity song(String? g) => SongEntity(
      id: '1',
      title: 'T',
      artist: 'A',
      genre: g,
      duration: 1,
      uri: 'u',
      isLocal: false,
    );
    expect(song(' Indie, Pop ,, ').genres, ['Indie', 'Pop']);
    expect(song(null).genres, isEmpty);
  });

  test('AiConfig.autoHours and AiUserStatus.fromJson', () {
    expect(AiConfig.fromJson({'auto_hours': 24}).autoHours, 24);
    expect(AiConfig.fromJson({}).autoHours, 0);
    final u = AiUserStatus.fromJson({
      'id': 2,
      'username': 'u',
      'state': 'running',
      'message': 'm',
      'analyzed_at': 1700000000,
      'plays': 5,
    });
    expect(
      [u.id, u.username, u.running, u.message, u.plays],
      [2, 'u', true, 'm', 5],
    );
    expect(u.analyzedAt, DateTime.fromMillisecondsSinceEpoch(1700000000000));
    final idle = AiUserStatus.fromJson({'id': 3, 'username': 'v'});
    expect(
      [idle.state, idle.running, idle.analyzedAt, idle.plays],
      ['idle', false, null, 0],
    );
  });
}
