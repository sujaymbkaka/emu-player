import 'package:emu_player/screens/full_player_screen.dart';
import 'package:emu_player/services/library_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('lyrics can be added, saved, and shown without framework errors',
      (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await LibraryService.instance.init();
    final player = AudioPlayer();
    addTearDown(player.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: FullPlayerScreen(
          player: player,
          tracks: const [
            PlayerTrackInfo(
              title: 'Test song',
              artist: 'Test artist',
              path: '/music/test.mp3',
            ),
          ],
          initialIndex: 0,
          artworkBuilder: (_, __) => const ColoredBox(color: Colors.black),
          isFavorite: (_) => false,
          onToggleFavorite: (_) async {},
          onVisualizer: (_) {},
          onEqualizer: () {},
          onTogglePlayback: () {},
          onNext: () {},
          onPrevious: () {},
          onToggleShuffle: () async {},
          onCycleRepeat: () async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '[00:01.00]Test lyric');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(
      LibraryService.instance.lyricsFor('/music/test.mp3'),
      '[00:01.00]Test lyric',
    );
    expect(find.text('Test lyric'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
