import 'package:emu_player/services/library_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('saves and clears lyrics by song path', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final library = LibraryService.instance;
    await library.init();

    await library.saveLyrics('/music/first.mp3', '[00:01.00]First line');
    await library.saveLyrics('/music/second.mp3', 'Second song');
    await library.rememberLastPlayedPath('/music/second.mp3');

    expect(
      library.lyricsFor('/music/first.mp3'),
      '[00:01.00]First line',
    );
    expect(library.lyricsFor('/music/second.mp3'), 'Second song');
    expect(library.lastPlayedPath, '/music/second.mp3');

    await library.saveLyrics('/music/first.mp3', '');

    expect(library.lyricsFor('/music/first.mp3'), isNull);
    expect(library.lyricsFor('/music/second.mp3'), 'Second song');

    await library.forgetSong('/music/second.mp3');
    expect(library.lastPlayedPath, isNull);
  });
}
