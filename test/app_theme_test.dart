import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:emu_player/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final controller = AppThemeController.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await controller.load();
  });

  test('persists only the light or dark app appearance', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('emu_appearance', 'light');
    await preferences.setInt('emu_accent', const Color(0xFF008577).toARGB32());
    await preferences.setInt(
      'emu_background',
      const Color(0xFF101010).toARGB32(),
    );
    await preferences.setInt(
      'emu_card_color',
      const Color(0xFF202020).toARGB32(),
    );

    await controller.load();

    expect(controller.appearance, EmuAppearance.light);
    expect(controller.themeMode, ThemeMode.light);
    expect(controller.lightTheme.brightness, Brightness.light);
    expect(controller.darkTheme.brightness, Brightness.dark);
    expect(preferences.containsKey('emu_accent'), isFalse);
    expect(preferences.containsKey('emu_background'), isFalse);
    expect(preferences.containsKey('emu_card_color'), isFalse);
  });

  test('persists animation preferences and restores theme defaults', () async {
    await controller.setDynamicAlbumColors(true);
    await controller.setAnimatedBackgrounds(false);
    await controller.setBatterySaver(true);
    await controller.setVisualizerEnabled(false);
    await controller.setVisualizerBackgroundEffects(false);
    await controller.setVisualizerStyle(VisualizerStyle.waveformMirrored);
    await controller.setVisualizerSensitivity(VisualizerSensitivity.high);

    await controller.load();
    expect(controller.dynamicAlbumColors, isTrue);
    expect(controller.animatedBackgrounds, isFalse);
    expect(controller.batterySaver, isTrue);
    expect(controller.visualizerEnabled, isFalse);
    expect(controller.visualizerBackgroundEffects, isFalse);
    expect(controller.visualizerStyle, VisualizerStyle.waveformMirrored);
    expect(controller.visualizerSensitivity, VisualizerSensitivity.high);

    await controller.restoreDefaults();

    expect(controller.appearance, EmuAppearance.dark);
    expect(controller.dynamicAlbumColors, isFalse);
    expect(controller.animatedBackgrounds, isTrue);
    expect(controller.batterySaver, isFalse);
    expect(controller.visualizerEnabled, isTrue);
    expect(controller.visualizerBackgroundEffects, isTrue);
    expect(controller.visualizerStyle, VisualizerStyle.gradient);
    expect(controller.visualizerSensitivity, VisualizerSensitivity.medium);
  });

  test('removes the obsolete full-player background preference', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('emu_full_player_background', 'aloneLofi');

    await controller.load();

    expect(preferences.containsKey('emu_full_player_background'), isFalse);
  });
}
