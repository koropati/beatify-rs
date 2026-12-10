import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/features/music_player/data/models/home_feed_model.dart';

void main() {
  test('homeFeedFromJson parses stats and sections', () {
    final feed = homeFeedFromJson({
      'stats': {
        'total_plays': 4,
        'total_seconds': 600,
        'top_artists': [
          {'name': 'X', 'plays': 3},
        ],
        'top_genres': [
          {'name': 'Pop', 'plays': 3},
        ],
      },
      'sections': [
        {
          'key': 'for_you',
          'title': 'Rekomendasi untukmu',
          'songs': [
            {
              'id': 7,
              'title': 'A2',
              'artist': 'X',
              'album': null,
              'genre': 'Pop',
              'duration': 5,
              'file_url': 'https://h/api/songs/stream/7',
              'cover_image_url': null,
            },
          ],
        },
        {'key': 'artist_mix', 'title': 'Mix X', 'songs': []},
      ],
      'artists': [
        {'name': 'X', 'song_count': 2, 'cover_image_url': null},
      ],
      'albums': [
        {
          'name': 'Satu',
          'artist': 'X',
          'song_count': 2,
          'total_seconds': 10,
          'cover_image_url': null,
        },
      ],
    });
    expect((feed.stats.totalPlays, feed.stats.totalSeconds), (4, 600));
    expect(feed.stats.topArtists.single.name, 'X');
    expect(feed.stats.topGenres.single.plays, 3);
    final s = feed.sections.first;
    expect((s.key, s.title), ('for_you', 'Rekomendasi untukmu'));
    expect((s.isMix, feed.sections.last.isMix), (false, true));
    expect(feed.artists.single.songCount, 2);
    expect(feed.albums.single.name, 'Satu');
    expect((s.songs.single.id, s.songs.single.genre), ('7', 'Pop'));
  });
}
