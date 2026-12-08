import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/responsive_layout.dart';
import '../widgets/emu_brand_title.dart';

import 'package:just_audio/just_audio.dart';

class EqualizerScreen extends StatefulWidget {
  final AndroidEqualizer? equalizer;

  const EqualizerScreen({super.key, this.equalizer});

  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  AndroidEqualizerParameters? parameters;
  List<double> baseGains = [];

  bool loading = true;
  bool enabled = true;
  String? error;

  double bassBoost = 0;
  double vocalBoost = 0;
  double trebleBoost = 0;

  String selectedPreset = 'Normal';
  Timer? _gainUpdateTimer;
  bool _gainUpdatePending = false;

  final Map<String, List<double>> presets = const {
    'Normal': [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    'Clear': [-2, -1, 0, 2, 3, 3, 2, 1, 0, 0],
    'Bass': [4, 3, 1, 0, 0, 0, 0, -1, -2, -2],
    'Vocal': [-2, -1, 0, 1, 3, 4, 3, 1, -1, -2],
    'Bass + Vocal': [2, 2, 1, 2, 3, 3, 2, 1, -1, -2],
    'Rock': [5, 4, 1, -1, -2, 1, 3, 4, 5, 5],
    'Pop': [-1, 2, 4, 5, 2, -1, -1, 1, 2, 3],
    'Jazz': [4, 3, 1, 2, -2, -2, 0, 2, 3, 4],
    'Classical': [4, 3, 2, 1, -1, -1, 0, 2, 3, 4],
    'Dance': [5, 4, 1, 0, -2, -2, 1, 2, 4, 5],
  };

  @override
  void initState() {
    super.initState();
    if (widget.equalizer == null) {
      loading = false;
      error =
          'The native equalizer is unavailable on this device. Playback remains available.';
    } else {
      _loadEqualizer();
    }
  }

  Future<void> _loadEqualizer() async {
    final equalizer = widget.equalizer;
    if (equalizer == null) return;

    try {
      // The native effect may never report parameters on unsupported devices.
      // Bound the wait so the screen cannot spin forever.
      final result = await equalizer.parameters.timeout(
        const Duration(seconds: 6),
        onTimeout: () => throw TimeoutException(
          'Android audio effect did not initialize. Try starting a song first.',
        ),
      );

      if (result.bands.isEmpty) {
        throw StateError(
          'No equalizer frequency bands were provided by Android.',
        );
      }

      if (!mounted) return;
      setState(() {
        parameters = result;
        baseGains = result.bands.map((band) => band.gain).toList();
        selectedPreset =
            baseGains.every((gain) => gain.abs() < .05) ? 'Normal' : 'Custom';
        enabled = equalizer.enabled;
        loading = false;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        loading = false;
        error = e.toString();
      });
    }
  }

  double _bassWeight(int index) {
    final frequency = parameters!.bands[index].centerFrequency;
    if (frequency <= 80) return 1;
    return ((250 - frequency) / 170).clamp(0.0, 1.0).toDouble();
  }

  double _vocalWeight(int index) {
    final frequency = parameters!.bands[index].centerFrequency;
    final weight =
        frequency <= 1000 ? (frequency - 200) / 800 : (5000 - frequency) / 4000;
    return weight.clamp(0.0, 1.0).toDouble();
  }

  double _trebleWeight(int index) {
    final frequency = parameters!.bands[index].centerFrequency;
    return ((frequency - 2500) / 5500).clamp(0.0, 1.0).toDouble();
  }

  double _displayGain(int index) {
    return baseGains[index] +
        bassBoost * _bassWeight(index) +
        vocalBoost * _vocalWeight(index) +
        trebleBoost * _trebleWeight(index);
  }

  void _scheduleGainUpdate() {
    _gainUpdatePending = true;
    if (_gainUpdateTimer?.isActive ?? false) return;

    _gainUpdateTimer = Timer(const Duration(milliseconds: 40), () {
      _gainUpdateTimer = null;
      if (!_gainUpdatePending) return;
      _gainUpdatePending = false;
      unawaited(_applyGains());
    });
  }

  void _cancelScheduledGainUpdate() {
    _gainUpdateTimer?.cancel();
    _gainUpdateTimer = null;
    _gainUpdatePending = false;
  }

  Future<void> _applyGains() async {
    _cancelScheduledGainUpdate();
    final p = parameters;
    if (p == null) return;

    try {
      await Future.wait<void>([
        for (var i = 0; i < p.bands.length; i++)
          p.bands[i].setGain(
            _displayGain(i).clamp(p.minDecibels, p.maxDecibels).toDouble(),
          ),
      ]);
    } catch (error) {
      debugPrint('Equalizer gain update failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Equalizer update failed: $error')),
        );
      }
    }
  }

  void _setBandGain(int index, double value) {
    final adjustment = bassBoost * _bassWeight(index) +
        vocalBoost * _vocalWeight(index) +
        trebleBoost * _trebleWeight(index);

    setState(() {
      baseGains[index] = value - adjustment;
      selectedPreset = 'Custom';
    });
    _scheduleGainUpdate();
  }

  double _interpolate(List<double> values, int index, int count) {
    if (count <= 1) return values[0];

    final position = index * (values.length - 1) / (count - 1);
    final low = position.floor();
    final high = position.ceil();

    if (low == high) return values[low];

    final fraction = position - low;
    return values[low] * (1 - fraction) + values[high] * fraction;
  }

  Future<void> _selectPreset(String preset) async {
    final p = parameters;
    if (p == null) return;

    final values = presets[preset];
    if (values == null) return;

    setState(() {
      selectedPreset = preset;
      bassBoost = 0;
      vocalBoost = 0;
      trebleBoost = 0;

      baseGains = List.generate(
        p.bands.length,
        (i) => _interpolate(values, i, p.bands.length),
      );
    });

    await _applyGains();
  }

  Future<void> _reset() async {
    final p = parameters;
    if (p == null) return;

    setState(() {
      selectedPreset = 'Normal';
      bassBoost = 0;
      vocalBoost = 0;
      trebleBoost = 0;
      baseGains = List.filled(p.bands.length, 0);
    });

    await _applyGains();
  }

  Future<void> _toggleEqualizer(bool value) async {
    final equalizer = widget.equalizer;
    if (equalizer == null) return;

    try {
      await equalizer.setEnabled(value);

      if (!mounted) return;
      setState(() => enabled = value);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Equalizer error: $e')));
    }
  }

  @override
  void dispose() {
    final applyPendingGains = _gainUpdatePending;
    _cancelScheduledGainUpdate();
    if (applyPendingGains) unawaited(_applyGains());
    super.dispose();
  }

  String _frequencyLabel(double frequency) {
    if (frequency >= 1000) {
      return '${(frequency / 1000).toStringAsFixed(1)} kHz';
    }
    return '${frequency.round()} Hz';
  }

  @override
  Widget build(BuildContext context) {
    final p = parameters;
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        foregroundColor: colors.onSurface,
        title: const EmuBrandTitle(screenTitle: 'Equalizer'),
        actions: [
          IconButton(
            tooltip: 'Reset',
            onPressed: loading || p == null ? null : _reset,
            icon: const Icon(Icons.restart_alt),
          ),
        ],
      ),
      body: loading
          ? Center(
              child: CircularProgressIndicator(color: colors.primary),
            )
          : error != null
              ? _errorView()
              : p == null
                  ? const Center(child: Text('Equalizer unavailable'))
                  : _equalizerView(p),
    );
  }

  Widget _errorView() {
    final equalizerUnavailable = widget.equalizer == null;
    final colors = Theme.of(context).colorScheme;

    return Center(
      child: Padding(
        padding: responsivePagePadding(
          context,
          left: 24,
          top: 24,
          right: 24,
          bottom: 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.equalizer, color: colors.error, size: 48),
            const SizedBox(height: 16),
            Text(
              equalizerUnavailable
                  ? 'Equalizer unavailable'
                  : 'Equalizer could not start',
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              error ?? 'Native audio effect is unavailable.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurface.withValues(alpha: .65)),
            ),
            const SizedBox(height: 18),
            if (!equalizerUnavailable)
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    loading = true;
                    error = null;
                  });
                  _loadEqualizer();
                },
                child: const Text('Retry'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _equalizerView(AndroidEqualizerParameters p) {
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Equalizer Power',
                  style: TextStyle(color: colors.onSurface, fontSize: 16),
                ),
              ),
              Switch(
                value: enabled,
                activeThumbColor: colors.primary,
                onChanged: _toggleEqualizer,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Sound profile',
          style: TextStyle(
            color: colors.onSurface,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Choose a starting point, then fine-tune bass, vocals, and treble.',
          style: TextStyle(
            color: colors.onSurface.withValues(alpha: .65),
            fontSize: 13,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: presets.keys.map((name) {
            return FilterChip(
              label: Text(name),
              selected: name == selectedPreset,
              selectedColor: colors.primary.withValues(alpha: .2),
              checkmarkColor: colors.primary,
              onSelected: enabled ? (_) => _selectPreset(name) : null,
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        Text(
          'Sound varies by device and headphones. Strong boosts can cause distortion.',
          style: TextStyle(
            color: colors.onSurface.withValues(alpha: .54),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Frequency bands (${p.bands.length} detected)',
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 17,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        ...List.generate(p.bands.length, (index) {
          final band = p.bands[index];
          final gain = _displayGain(index)
              .clamp(p.minDecibels, p.maxDecibels)
              .toDouble();

          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _frequencyLabel(band.centerFrequency),
                        style: TextStyle(color: colors.onSurface),
                      ),
                    ),
                    Text(
                      '${gain.toStringAsFixed(1)} dB',
                      style: TextStyle(color: colors.primary),
                    ),
                  ],
                ),
                Slider(
                  value: gain,
                  min: p.minDecibels,
                  max: p.maxDecibels,
                  activeColor: colors.primary,
                  inactiveColor: colors.onSurface.withValues(alpha: .24),
                  onChanged:
                      enabled ? (value) => _setBandGain(index, value) : null,
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: 12),
        _boostControl(
          title: 'Bass Boost',
          value: bassBoost,
          icon: Icons.graphic_eq,
          onChanged: (value) {
            setState(() {
              bassBoost = value;
              selectedPreset = 'Custom';
            });
            _scheduleGainUpdate();
          },
        ),
        const SizedBox(height: 12),
        _boostControl(
          title: 'Vocal Clarity',
          value: vocalBoost,
          maxBoost: 6,
          icon: Icons.record_voice_over_outlined,
          onChanged: (value) {
            setState(() {
              vocalBoost = value;
              selectedPreset = 'Custom';
            });
            _scheduleGainUpdate();
          },
        ),
        const SizedBox(height: 12),
        _boostControl(
          title: 'Treble Boost',
          value: trebleBoost,
          icon: Icons.high_quality,
          onChanged: (value) {
            setState(() {
              trebleBoost = value;
              selectedPreset = 'Custom';
            });
            _scheduleGainUpdate();
          },
        ),
        const SizedBox(height: 20),
        Text(
          'Virtualizer is not included because this audio engine does not expose a built-in Android Virtualizer control.',
          style: TextStyle(
            color: colors.onSurface.withValues(alpha: .54),
            fontSize: 12,
          ),
        ),
      ],
    );
  }

  Widget _boostControl({
    required String title,
    required double value,
    required IconData icon,
    required ValueChanged<double> onChanged,
    double maxBoost = 12,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title, style: TextStyle(color: colors.onSurface)),
              ),
              Text(
                '+${value.toStringAsFixed(0)} dB',
                style: TextStyle(color: colors.primary),
              ),
            ],
          ),
          Slider(
            value: value,
            min: 0,
            max: maxBoost,
            divisions: maxBoost.round(),
            activeColor: colors.primary,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    );
  }
}
