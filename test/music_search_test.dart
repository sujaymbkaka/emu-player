import 'package:emu_player/utils/music_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('matches case-insensitively across fields and query word order', () {
    expect(
      matchesMusicSearch(
        '  swift   love ',
        title: 'Love Story',
        artist: 'Taylor Swift',
        album: 'Fearless',
      ),
      isTrue,
    );
  });

  test('blank search matches all songs and missing terms do not match', () {
    const song = {
      'title': 'Love Story',
      'artist': 'Taylor Swift',
      'album': 'Fearless',
    };

    expect(
      matchesMusicSearch(
        '   ',
        title: song['title']!,
        artist: song['artist']!,
        album: song['album']!,
      ),
      isTrue,
    );
    expect(
      matchesMusicSearch(
        'unavailable artist',
        title: song['title']!,
        artist: song['artist']!,
        album: song['album']!,
      ),
      isFalse,
    );
  });
}
