import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_theme.dart';
import '../services/android_integration_service.dart';
import '../widgets/emu_brand_title.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  final AppThemeController _theme = AppThemeController.instance;
  bool _notificationsEnabled = false;
  bool _loadingNotificationStatus = true;

  @override
  void initState() {
    super.initState();
    _theme.addListener(_onThemeChanged);
    WidgetsBinding.instance.addObserver(this);
    _refreshNotificationStatus();
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshNotificationStatus();
  }

  @override
  void dispose() {
    _theme.removeListener(_onThemeChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refreshNotificationStatus() async {
    if (!AndroidIntegrationService.instance.isSupported) {
      if (mounted) setState(() => _loadingNotificationStatus = false);
      return;
    }
    try {
      final enabled = await AndroidIntegrationService.instance
          .notificationPermissionGranted();
      if (mounted) {
        setState(() {
          _notificationsEnabled = enabled;
          _loadingNotificationStatus = false;
        });
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _loadingNotificationStatus = false);
      _showMessage('Could not check notification permission: ${error.message}');
    }
  }

  Future<void> _setNotificationsEnabled(bool value) async {
    try {
      if (value) {
        final granted = await AndroidIntegrationService.instance
            .requestNotificationPermission();
        if (mounted) setState(() => _notificationsEnabled = granted);
        if (!granted) _showMessage('Notification permission was not granted.');
      } else {
        await AndroidIntegrationService.instance.openNotificationSettings();
      }
    } on PlatformException catch (error) {
      _showMessage(
          'Could not update notification permission: ${error.message}');
    }
  }

  Future<void> _pinWidget() async {
    try {
      final requested =
          await AndroidIntegrationService.instance.pinMusicWidget();
      if (!requested) {
        _showMessage('Widget pinning is not supported on this launcher.');
      }
    } on PlatformException catch (error) {
      _showMessage('Could not open the widget picker: ${error.message}');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const EmuBrandTitle(screenTitle: 'Settings'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          _sectionTitle(context, 'Appearance'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('App theme'),
                  const SizedBox(height: 10),
                  SegmentedButton<EmuAppearance>(
                    segments: const <ButtonSegment<EmuAppearance>>[
                      ButtonSegment(
                        value: EmuAppearance.dark,
                        label: Text('Dark'),
                        icon: Icon(Icons.dark_mode_outlined),
                      ),
                      ButtonSegment(
                        value: EmuAppearance.light,
                        label: Text('Light'),
                        icon: Icon(Icons.light_mode_outlined),
                      ),
                    ],
                    selected: <EmuAppearance>{_theme.appearance},
                    onSelectionChanged: (value) =>
                        _theme.setAppearance(value.first),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(Icons.album_outlined, color: colors.primary),
                  title: const Text('Dynamic album colors'),
                  subtitle: const Text(
                    'Use artwork colors in the player background.',
                  ),
                  value: _theme.dynamicAlbumColors,
                  onChanged: _theme.setDynamicAlbumColors,
                ),
                SwitchListTile(
                  secondary:
                      Icon(Icons.auto_awesome_outlined, color: colors.primary),
                  title: const Text('Animated backgrounds'),
                  subtitle:
                      const Text('Animate subtle player background effects.'),
                  value: _theme.animatedBackgrounds,
                  onChanged: _theme.setAnimatedBackgrounds,
                ),
                SwitchListTile(
                  secondary: Icon(Icons.battery_saver, color: colors.primary),
                  title: const Text('Battery-saving mode'),
                  subtitle:
                      const Text('Pause player animations while enabled.'),
                  value: _theme.batterySaver,
                  onChanged: _theme.setBatterySaver,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _sectionTitle(context, 'Live visualizer'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(Icons.graphic_eq, color: colors.primary),
                  title: const Text('Enable live visualizer'),
                  subtitle: const Text(
                    'Uses Android audio-session capture while the visualizer is open.',
                  ),
                  value: _theme.visualizerEnabled,
                  onChanged: _theme.setVisualizerEnabled,
                ),
                SwitchListTile(
                  secondary:
                      Icon(Icons.blur_on_outlined, color: colors.primary),
                  title: const Text('Album-art background effects'),
                  subtitle: const Text(
                    'Show a blurred album-art glow behind the spectrum.',
                  ),
                  value: _theme.visualizerBackgroundEffects,
                  onChanged: _theme.visualizerEnabled
                      ? _theme.setVisualizerBackgroundEffects
                      : null,
                ),
                if (_theme.visualizerEnabled) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                    child: DropdownButtonFormField<VisualizerStyle>(
                      initialValue: _theme.visualizerStyle,
                      decoration:
                          const InputDecoration(labelText: 'Default style'),
                      items: [
                        for (final style in VisualizerStyle.values)
                          DropdownMenuItem(
                            value: style,
                            child: Text(_visualizerStyleLabel(style)),
                          ),
                      ],
                      onChanged: (style) {
                        if (style != null) _theme.setVisualizerStyle(style);
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                    child: DropdownButtonFormField<VisualizerSensitivity>(
                      initialValue: _theme.visualizerSensitivity,
                      decoration:
                          const InputDecoration(labelText: 'Sensitivity'),
                      items: [
                        for (final sensitivity in VisualizerSensitivity.values)
                          DropdownMenuItem(
                            value: sensitivity,
                            child: Text(_sensitivityLabel(sensitivity)),
                          ),
                      ],
                      onChanged: (sensitivity) {
                        if (sensitivity != null) {
                          _theme.setVisualizerSensitivity(sensitivity);
                        }
                      },
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(
                      'Android may ask for microphone permission. The visualizer is attached to Emu Player’s audio session; it does not record microphone audio. Capture support varies by device.',
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionTitle(context, 'Android integration'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.widgets_outlined, color: colors.primary),
                  title: const Text('Home-screen music widgets'),
                  subtitle: const Text(
                    'Pin the 2×1, 4×1 or 4×2 widget from your launcher.',
                  ),
                  trailing: const Icon(Icons.add),
                  onTap: _pinWidget,
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.lock_outline),
                  title: Text('Lock-screen controls'),
                  subtitle: Text(
                    'Provided by the active Android media session.',
                  ),
                  trailing: Icon(Icons.check_circle_outline),
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.bluetooth),
                  title: Text('Bluetooth and headset controls'),
                  subtitle: Text(
                    'Media buttons control playback; disconnect pauses music.',
                  ),
                  trailing: Icon(Icons.check_circle_outline),
                ),
                const Divider(height: 1),
                const ListTile(
                  leading: Icon(Icons.directions_car_outlined),
                  title: Text('Android Auto'),
                  subtitle: Text(
                    'Browse local songs, artists, albums and playlists. '
                    'Car availability depends on app eligibility and approval.',
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.notifications_active_outlined),
                  title: const Text('Playback notifications'),
                  subtitle: Text(
                    _loadingNotificationStatus
                        ? 'Checking permission…'
                        : _notificationsEnabled
                            ? 'Notification permission is enabled.'
                            : 'Allow permission for playback notifications.',
                  ),
                  value: _notificationsEnabled,
                  onChanged: _loadingNotificationStatus ||
                          !AndroidIntegrationService.instance.isSupported
                      ? null
                      : _setNotificationsEnabled,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () async {
              await _theme.restoreDefaults();
              if (!mounted) return;
              _showMessage('Appearance settings restored.');
            },
            icon: const Icon(Icons.restart_alt),
            label: const Text('Restore default appearance'),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(
          title,
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
      );

  String _visualizerStyleLabel(VisualizerStyle style) => switch (style) {
        VisualizerStyle.classic => 'Classic bars',
        VisualizerStyle.rounded => 'Rounded bars',
        VisualizerStyle.mirrored => 'Mirrored spectrum',
        VisualizerStyle.gradient => 'Gradient spectrum',
        VisualizerStyle.waveform => 'Waveform line',
        VisualizerStyle.waveformMirrored => 'Mirrored waveform',
        VisualizerStyle.waveformGradient => 'Gradient waveform',
      };

  String _sensitivityLabel(VisualizerSensitivity sensitivity) =>
      switch (sensitivity) {
        VisualizerSensitivity.low => 'Low',
        VisualizerSensitivity.medium => 'Medium',
        VisualizerSensitivity.high => 'High',
      };
}
