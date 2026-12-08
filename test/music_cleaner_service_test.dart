import 'package:flutter_test/flutter_test.dart';
import 'package:emu_player/services/music_cleaner_service.dart';
import 'package:emu_player/services/music_library_service.dart';

void main() {
  MusicFileInspection file({
    required int id,
    required String path,
    required String? hash,
  }) {
    return MusicFileInspection(
      file: LocalMusicFile(
        id: id,
        title: 'Track',
        artist: 'Artist',
        album: 'Album',
        path: path,
        displayName: 'Track.mp3',
        extension: 'mp3',
        size: 1024,
        durationMs: 180000,
        albumId: 1,
        uri: 'content://media/external/audio/media/$id',
      ),
      sizeBytes: 1024,
      hash: hash,
      artworkAvailable: true,
      issue: null,
    );
  }

  test('groups exact file-content duplicates by SHA-256', () {
    final groups = MusicCleanerService.findDuplicateGroups([
      file(id: 1, path: '/music/first.mp3', hash: 'same-content'),
      file(id: 2, path: '/music/copy.mp3', hash: 'same-content'),
    ]);

    expect(groups, hasLength(1));
    expect(groups.single.exactContentMatch, isTrue);
    expect(
        groups.single.files.map((item) => item.file.id), containsAll([1, 2]));
  });

  test('reports metadata matches as possible, not exact, duplicates', () {
    final groups = MusicCleanerService.findDuplicateGroups([
      file(id: 1, path: '/music/first.mp3', hash: 'hash-one'),
      file(id: 2, path: '/music/copy.mp3', hash: 'hash-two'),
    ]);

    expect(groups, hasLength(1));
    expect(groups.single.exactContentMatch, isFalse);
    expect(groups.single.matchReason, contains('possible duplicates'));
  });
}
