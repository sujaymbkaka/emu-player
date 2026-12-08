import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:emu_player/widgets/emu_brand_title.dart';

void main() {
  testWidgets('brand title shows the app icon, name, tagline, and screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: EmuBrandTitle(screenTitle: 'Settings'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Emu Player'), findsOneWidget);
    expect(find.text('Settings · Feel the Music'), findsOneWidget);
    expect(
      tester.widget<Image>(find.byType(Image)).semanticLabel,
      'Emu Player app icon',
    );
    expect(tester.takeException(), isNull);
  });
}
