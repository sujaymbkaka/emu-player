import 'package:emu_player/widgets/liquid_glass_info_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('card opens from its content without intercepting child controls',
      (
    tester,
  ) async {
    var cardTaps = 0;
    var controlTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: LiquidGlassInfoCard(
              primaryColor: const Color(0xFF8855CC),
              secondaryColor: const Color(0xFF336699),
              onTap: () => cardTaps++,
              child: Row(
                children: [
                  const Text('Song'),
                  TextButton(
                    onPressed: () => controlTaps++,
                    child: const Text('Control'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Song'));
    await tester.pump();
    expect(cardTaps, 1);

    await tester.tap(find.text('Control'));
    await tester.pump();
    expect(controlTaps, 1);
    expect(cardTaps, 1);
  });

  testWidgets('press feedback scales the card and restores it on release', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiquidGlassInfoCard(
            primaryColor: const Color(0xFF8855CC),
            secondaryColor: const Color(0xFF336699),
            onTap: () {},
            child: const SizedBox(
              width: 240,
              height: 72,
              child: Center(child: Text('Song')),
            ),
          ),
        ),
      ),
    );

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('Song')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, .985);

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
  });

  testWidgets('card without a tap action still leaves controls interactive', (
    tester,
  ) async {
    var controlTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: LiquidGlassInfoCard(
              primaryColor: const Color(0xFF8855CC),
              secondaryColor: const Color(0xFF336699),
              child: Row(
                children: [
                  const Text('Song'),
                  TextButton(
                    onPressed: () => controlTaps++,
                    child: const Text('Control'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Song'));
    await tester.pump();
    expect(controlTaps, 0);

    await tester.tap(find.text('Control'));
    await tester.pump();
    expect(controlTaps, 1);
  });

  testWidgets('card background follows the active theme brightness', (
    tester,
  ) async {
    Color topBackgroundColor() {
      final background = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .firstWhere((box) =>
              box.decoration is BoxDecoration &&
              (box.decoration as BoxDecoration).gradient != null);
      final decoration = background.decoration as BoxDecoration;
      final gradient = decoration.gradient! as LinearGradient;
      return gradient.colors.first;
    }

    Widget buildCard(ThemeMode themeMode) => MaterialApp(
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: themeMode,
          home: Scaffold(
            body: LiquidGlassInfoCard(
              primaryColor: const Color(0xFF552C83),
              secondaryColor: const Color(0xFF171126),
              reduceEffects: true,
              child: const SizedBox(height: 72),
            ),
          ),
        );

    await tester.pumpWidget(buildCard(ThemeMode.light));
    expect(topBackgroundColor().computeLuminance(), greaterThan(.5));

    await tester.pumpWidget(buildCard(ThemeMode.dark));
    await tester.pump(const Duration(milliseconds: 250));
    expect(topBackgroundColor().computeLuminance(), lessThan(.5));
  });
}
