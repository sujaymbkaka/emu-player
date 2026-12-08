import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum EmuAppearance { dark, light }

enum VisualizerStyle {
  classic,
  rounded,
  mirrored,
  gradient,
  waveform,
  waveformMirrored,
  waveformGradient,
}

enum VisualizerSensitivity { low, medium, high }

class AppThemeController extends ChangeNotifier {
  AppThemeController._();

  static final AppThemeController instance = AppThemeController._();

  EmuAppearance _appearance = EmuAppearance.dark;
  bool _dynamicAlbumColors = false;
  bool _animatedBackgrounds = true;
  bool _batterySaver = false;
  bool _visualizerEnabled = true;
  bool _visualizerBackgroundEffects = true;
  VisualizerStyle _visualizerStyle = VisualizerStyle.gradient;
  VisualizerSensitivity _visualizerSensitivity = VisualizerSensitivity.medium;

  EmuAppearance get appearance => _appearance;
  bool get dynamicAlbumColors => _dynamicAlbumColors;
  bool get animatedBackgrounds => _animatedBackgrounds;
  bool get batterySaver => _batterySaver;
  bool get visualizerEnabled => _visualizerEnabled;
  bool get visualizerBackgroundEffects => _visualizerBackgroundEffects;
  VisualizerStyle get visualizerStyle => _visualizerStyle;
  VisualizerSensitivity get visualizerSensitivity => _visualizerSensitivity;

  Brightness get brightness =>
      _appearance == EmuAppearance.light ? Brightness.light : Brightness.dark;

  ThemeMode get themeMode =>
      _appearance == EmuAppearance.light ? ThemeMode.light : ThemeMode.dark;

  ThemeData get darkTheme => EmuThemes.build(
        brightness: Brightness.dark,
      );

  ThemeData get lightTheme => EmuThemes.build(
        brightness: Brightness.light,
      );

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in <String>[
      'emu_full_player_background',
      'emu_accent',
      'emu_background',
      'emu_card_color',
    ]) {
      if (prefs.containsKey(key)) await prefs.remove(key);
    }
    _appearance = EmuAppearance.values.firstWhere(
      (value) => value.name == prefs.getString('emu_appearance'),
      orElse: () => EmuAppearance.dark,
    );
    _dynamicAlbumColors = prefs.getBool('emu_dynamic_album_colors') ?? false;
    _animatedBackgrounds = prefs.getBool('emu_animated_backgrounds') ?? true;
    _batterySaver = prefs.getBool('emu_battery_saver') ?? false;
    _visualizerEnabled = prefs.getBool('emu_visualizer_enabled') ?? true;
    _visualizerBackgroundEffects =
        prefs.getBool('emu_visualizer_background_effects') ?? true;
    _visualizerStyle = VisualizerStyle.values.firstWhere(
      (value) => value.name == prefs.getString('emu_visualizer_style'),
      orElse: () => VisualizerStyle.gradient,
    );
    _visualizerSensitivity = VisualizerSensitivity.values.firstWhere(
      (value) => value.name == prefs.getString('emu_visualizer_sensitivity'),
      orElse: () => VisualizerSensitivity.medium,
    );
    notifyListeners();
  }

  Future<void> setAppearance(EmuAppearance appearance) async {
    _appearance = appearance;
    notifyListeners();
    await _saveString('emu_appearance', appearance.name);
  }

  Future<void> setDynamicAlbumColors(bool value) async {
    _dynamicAlbumColors = value;
    notifyListeners();
    await _saveBool('emu_dynamic_album_colors', value);
  }

  Future<void> setAnimatedBackgrounds(bool value) async {
    _animatedBackgrounds = value;
    notifyListeners();
    await _saveBool('emu_animated_backgrounds', value);
  }

  Future<void> setBatterySaver(bool value) async {
    _batterySaver = value;
    notifyListeners();
    await _saveBool('emu_battery_saver', value);
  }

  Future<void> setVisualizerEnabled(bool value) async {
    _visualizerEnabled = value;
    notifyListeners();
    await _saveBool('emu_visualizer_enabled', value);
  }

  Future<void> setVisualizerBackgroundEffects(bool value) async {
    _visualizerBackgroundEffects = value;
    notifyListeners();
    await _saveBool('emu_visualizer_background_effects', value);
  }

  Future<void> setVisualizerStyle(VisualizerStyle value) async {
    _visualizerStyle = value;
    notifyListeners();
    await _saveString('emu_visualizer_style', value.name);
  }

  Future<void> setVisualizerSensitivity(VisualizerSensitivity value) async {
    _visualizerSensitivity = value;
    notifyListeners();
    await _saveString('emu_visualizer_sensitivity', value.name);
  }

  Future<void> restoreDefaults() async {
    _appearance = EmuAppearance.dark;
    _dynamicAlbumColors = false;
    _animatedBackgrounds = true;
    _batterySaver = false;
    _visualizerEnabled = true;
    _visualizerBackgroundEffects = true;
    _visualizerStyle = VisualizerStyle.gradient;
    _visualizerSensitivity = VisualizerSensitivity.medium;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    for (final key in <String>[
      'emu_appearance',
      'emu_accent',
      'emu_background',
      'emu_card_color',
      'emu_dynamic_album_colors',
      'emu_animated_backgrounds',
      'emu_battery_saver',
      'emu_visualizer_enabled',
      'emu_visualizer_background_effects',
      'emu_visualizer_style',
      'emu_visualizer_sensitivity',
      'emu_app_icon',
    ]) {
      await prefs.remove(key);
    }
  }

  Future<void> _saveString(String key, String value) async =>
      (await SharedPreferences.getInstance()).setString(key, value);

  Future<void> _saveBool(String key, bool value) async =>
      (await SharedPreferences.getInstance()).setBool(key, value);
}

class EmuThemes {
  static const purple = Color(0xFF8B5CF6);

  static ThemeData get dark => build(brightness: Brightness.dark);
  static ThemeData get light => build(brightness: Brightness.light);

  static ThemeData build({
    required Brightness brightness,
  }) {
    final dark = brightness == Brightness.dark;
    final baseBackground =
        dark ? const Color(0xFF090B16) : const Color(0xFFF5F4FA);
    final surface = dark ? const Color(0xFF15182A) : Colors.white;
    final scheme = ColorScheme.fromSeed(
      seedColor: purple,
      brightness: brightness,
      surface: surface,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: baseBackground,
      colorScheme: scheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      dialogTheme: DialogThemeData(backgroundColor: surface),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        indicatorColor: scheme.primary.withValues(alpha: .18),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        thumbColor: scheme.primary,
      ),
    );
  }
}
