import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:emu_player/app_theme.dart';
import 'package:emu_player/screens/settings_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final controller = AppThemeController.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await controller.load();
  });

  testWidgets('theme selection updates the settings app theme', (
    tester,
  ) async {
    await tester.pumpWidget(
      AnimatedBuilder(
        animation: controller,
        builder: (context, _) => MaterialApp(
          theme: controller.lightTheme,
          darkTheme: controller.darkTheme,
          themeMode: controller.themeMode,
          home: const SettingsScreen(),
        ),
      ),
    );

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    expect(controller.appearance, EmuAppearance.light);
    expect(
      Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
      Brightness.light,
    );
  });

  testWidgets('settings switches update immediately when tapped', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: controller.darkTheme,
        home: const SettingsScreen(),
      ),
    );

    final setting = find.widgetWithText(
      SwitchListTile,
      'Dynamic album colors',
    );
    expect(tester.widget<SwitchListTile>(setting).value, isFalse);

    await tester.tap(find.text('Dynamic album colors'));
    await tester.pump();

    expect(tester.widget<SwitchListTile>(setting).value, isTrue);
  });

  testWidgets('appearance offers only light and dark themes', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: controller.darkTheme,
        home: const SettingsScreen(),
      ),
    );

    final themeSelector = tester.widget<SegmentedButton<EmuAppearance>>(
      find.byType(SegmentedButton<EmuAppearance>),
    );
    expect(themeSelector.segments, hasLength(2));
    expect(find.text('AMOLED'), findsNothing);
    expect(find.text('Accent colors'), findsNothing);
    expect(find.text('Custom background color'), findsNothing);
    expect(find.text('Custom card color'), findsNothing);
  });

  testWidgets('removed icon and live preview sections stay hidden', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: controller.darkTheme,
        home: const SettingsScreen(),
      ),
    );

    expect(find.text('App icon'), findsNothing);
    expect(find.text('Live preview'), findsNothing);
    expect(find.text('Full player background'), findsNothing);
  });
}
