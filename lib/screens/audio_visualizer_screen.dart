import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../app_theme.dart';
import '../services/audio_playback_service.dart';
import '../services/audio_visualizer_service.dart';
import '../widgets/emu_brand_title.dart';

typedef ArtworkLoader = Future<Uint8List?> Function();

class VisualizerTrack {
  const VisualizerTrack({
    required this.title,
    required this.artist,
    required this.artwork,
  });

  final String title;
  final String artist;
  final ArtworkLoader? artwork;
}

class AudioVisualizerScreen extends StatefulWidget {
  const AudioVisualizerScreen({
    required this.player,
    required this.tracks,
    required this.initialIndex,
    this.accent,
    super.key,
  });

  final AudioPlayer player;
  final List<VisualizerTrack> tracks;
  final int initialIndex;
  final Color? accent;

  @override
  State<AudioVisualizerScreen> createState() => _AudioVisualizerScreenState();
}

class _AudioVisualizerScreenState extends State<AudioVisualizerScreen>
    with WidgetsBindingObserver {
  final _visualizer = AudioVisualizerService.instance;
  final _theme = AppThemeController.instance;
  bool _controlsVisible = true;
  bool _acquired = false;
  bool _activating = false;
  bool _wantsVisualizer = true;
  String? _permissionMessage;
  int _requestedIndex = 0;
  final Map<int, Future<Uint8List?>> _artwork = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _requestedIndex = widget.initialIndex;
    _theme.addListener(_onThemeChanged);
    _visualizer.error.addListener(_onVisualizerError);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_confirmCapturePermission());
    });
  }

  Future<void> _confirmCapturePermission() async {
    if (!_theme.visualizerEnabled || !mounted) return;
    final continueCapture = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Visualize playback audio?'),
        content: const Text(
          'Android requires microphone permission for its audio visualizer. Emu Player attaches capture to its own playback session only; it does not record or save microphone audio.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (continueCapture == true) {
      await _activate();
    } else {
      setState(() {
        _wantsVisualizer = false;
        _permissionMessage = 'Audio capture was not started.';
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (_acquired) {
        _acquired = false;
        unawaited(_visualizer.release());
      }
    } else if (state == AppLifecycleState.resumed && _wantsVisualizer) {
      unawaited(_activate());
    }
  }

  void _onThemeChanged() {
    if (!_theme.visualizerEnabled && _acquired) {
      _wantsVisualizer = false;
      _acquired = false;
      unawaited(_visualizer.release());
    }
    if (mounted) setState(() {});
  }

  void _onVisualizerError() {
    if (mounted) setState(() {});
  }

  Future<void> _activate() async {
    if (!_theme.visualizerEnabled || _acquired || _activating) return;
    _activating = true;
    try {
      final started = await _visualizer.acquire();
      if (!mounted) {
        if (started) await _visualizer.release();
        return;
      }
      setState(() {
        _acquired = started;
        if (!started) _wantsVisualizer = false;
      });
    } finally {
      _activating = false;
    }
  }

  Future<Uint8List?> _artworkFor(int index) {
    return _artwork.putIfAbsent(index, () {
      final loader = widget.tracks[index].artwork;
      return loader == null ? Future<Uint8List?>.value() : loader();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _theme.removeListener(_onThemeChanged);
    _visualizer.error.removeListener(_onVisualizerError);
    if (_acquired) unawaited(_visualizer.release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return StreamBuilder<int?>(
      stream: widget.player.currentIndexStream,
      initialData: widget.player.currentIndex,
      builder: (context, indexSnapshot) {
        final streamIndex = indexSnapshot.data;
        final index = streamIndex == null ||
                streamIndex < 0 ||
                streamIndex >= widget.tracks.length
            ? _requestedIndex
            : streamIndex;
        final validIndex =
            index >= 0 && index < widget.tracks.length ? index : -1;
        final track = validIndex < 0 ? null : widget.tracks[validIndex];
        final accent = widget.accent ?? colors.primary;

        return Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (track != null)
                FutureBuilder<Uint8List?>(
                  future: _artworkFor(validIndex),
                  builder: (context, snapshot) => _VisualizerBackdrop(
                    artwork: snapshot.data,
                    accent: accent,
                    enabled: _theme.visualizerBackgroundEffects &&
                        !_theme.batterySaver,
                  ),
                )
              else
                _VisualizerBackdrop(
                  artwork: null,
                  accent: accent,
                  enabled: false,
                ),
              SafeArea(
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Exit full-screen visualizer',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        ),
                        const Expanded(
                          child: EmuBrandTitle(
                            screenTitle: 'Visualizer',
                            iconSize: 28,
                            foregroundColor: Colors.white,
                          ),
                        ),
                        if (_controlsVisible)
                          DropdownButtonHideUnderline(
                            child: DropdownButton<VisualizerStyle>(
                              value: _theme.visualizerStyle,
                              dropdownColor: colors.surface,
                              items: [
                                for (final style in VisualizerStyle.values)
                                  DropdownMenuItem(
                                    value: style,
                                    child: Text(_styleName(style)),
                                  ),
                              ],
                              onChanged: (style) {
                                if (style != null) {
                                  _theme.setVisualizerStyle(style);
                                }
                              },
                            ),
                          ),
                        IconButton(
                          tooltip: _controlsVisible
                              ? 'Hide controls'
                              : 'Show controls',
                          onPressed: () => setState(
                            () => _controlsVisible = !_controlsVisible,
                          ),
                          icon: Icon(
                            _controlsVisible
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                        ),
                      ],
                    ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(
                          () => _controlsVisible = !_controlsVisible,
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (track != null)
                                FutureBuilder<Uint8List?>(
                                  future: _artworkFor(validIndex),
                                  builder: (context, artworkSnapshot) {
                                    final bytes = artworkSnapshot.data;
                                    if (bytes == null || bytes.isEmpty) {
                                      return const SizedBox.shrink();
                                    }
                                    return Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 24),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(22),
                                        child: Image.memory(
                                          bytes,
                                          width: 124,
                                          height: 124,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              LiveSpectrum(
                                player: widget.player,
                                style: _theme.visualizerStyle,
                                sensitivity: _theme.visualizerSensitivity,
                                accent: accent,
                                height: _isWaveformStyle(
                                  _theme.visualizerStyle,
                                )
                                    ? 150
                                    : 190,
                                barCount: 48,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (track != null && _controlsVisible)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(26, 4, 26, 24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: .72),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  tooltip: 'Previous track',
                                  onPressed: widget.player.seekToPrevious,
                                  icon: const Icon(
                                    Icons.skip_previous_rounded,
                                    size: 38,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                StreamBuilder<PlayerState>(
                                  stream: widget.player.playerStateStream,
                                  initialData: widget.player.playerState,
                                  builder: (context, snapshot) {
                                    final playing =
                                        snapshot.data?.playing ?? false;
                                    return FilledButton(
                                      onPressed: () => playing
                                          ? AudioPlaybackService
                                              .instance.handler
                                              .pause()
                                          : AudioPlaybackService
                                              .instance.handler
                                              .play(),
                                      style: FilledButton.styleFrom(
                                        shape: const CircleBorder(),
                                        padding: const EdgeInsets.all(17),
                                        backgroundColor: accent,
                                        foregroundColor: Colors.white,
                                      ),
                                      child: Icon(
                                        playing
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        size: 30,
                                      ),
                                    );
                                  },
                                ),
                                const SizedBox(width: 14),
                                IconButton(
                                  tooltip: 'Next track',
                                  onPressed: widget.player.seekToNext,
                                  icon: const Icon(
                                    Icons.skip_next_rounded,
                                    size: 38,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    if (_visualizer.error.value != null && _controlsVisible)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
                        child: Text(
                          _visualizer.error.value!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .78),
                          ),
                        ),
                      ),
                    if (_permissionMessage != null &&
                        _visualizer.error.value == null &&
                        _controlsVisible)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 18),
                        child: Text(
                          _permissionMessage!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: .78),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _styleName(VisualizerStyle style) => switch (style) {
        VisualizerStyle.classic => 'Classic bars',
        VisualizerStyle.rounded => 'Rounded bars',
        VisualizerStyle.mirrored => 'Mirrored spectrum',
        VisualizerStyle.gradient => 'Gradient spectrum',
        VisualizerStyle.waveform => 'Waveform line',
        VisualizerStyle.waveformMirrored => 'Mirrored waveform',
        VisualizerStyle.waveformGradient => 'Gradient waveform',
      };
}

bool _isWaveformStyle(VisualizerStyle style) =>
    style == VisualizerStyle.waveform ||
    style == VisualizerStyle.waveformMirrored ||
    style == VisualizerStyle.waveformGradient;

class LiveSpectrum extends StatelessWidget {
  const LiveSpectrum({
    required this.player,
    required this.style,
    required this.sensitivity,
    required this.accent,
    required this.height,
    required this.barCount,
    super.key,
  });

  final AudioPlayer player;
  final VisualizerStyle style;
  final VisualizerSensitivity sensitivity;
  final Color accent;
  final double height;
  final int barCount;

  @override
  Widget build(BuildContext context) {
    final visualizer = AudioVisualizerService.instance;
    return StreamBuilder<PlayerState>(
      stream: player.playerStateStream,
      initialData: player.playerState,
      builder: (context, playerSnapshot) {
        return StreamBuilder<VisualizerFrame>(
          stream: visualizer.frames,
          initialData: visualizer.latestFrame,
          builder: (context, snapshot) {
            final frame = snapshot.data;
            return SizedBox(
              height: height,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    painter: _SpectrumPainter(
                      fft: frame?.fft,
                      waveform: frame?.waveform,
                      style: style,
                      sensitivity: sensitivity,
                      color: accent,
                      barCount: barCount,
                    ),
                  ),
                  if (frame == null)
                    Center(
                      child: Text(
                        playerSnapshot.data?.playing == true
                            ? 'Waiting for audio samples...'
                            : 'Start playback to visualize audio',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: .72),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  const _SpectrumPainter({
    required this.fft,
    required this.waveform,
    required this.style,
    required this.sensitivity,
    required this.color,
    required this.barCount,
  });

  final Uint8List? fft;
  final Uint8List? waveform;
  final VisualizerStyle style;
  final VisualizerSensitivity sensitivity;
  final Color color;
  final int barCount;

  double get _gain => switch (sensitivity) {
        VisualizerSensitivity.low => 0.72,
        VisualizerSensitivity.medium => 1,
        VisualizerSensitivity.high => 1.38,
      };

  @override
  void paint(Canvas canvas, Size size) {
    if (_isWaveformStyle(style)) {
      _paintWaveform(canvas, size);
      return;
    }
    final values = _spectrumValues();
    if (values.isEmpty) return;
    final mirrored = style == VisualizerStyle.mirrored;
    final gap = size.width / (values.length * 3);
    final barWidth = math
        .max(1.0, (size.width - gap * (values.length - 1)) / values.length)
        .toDouble();
    final paint = Paint()..style = PaintingStyle.fill;
    for (var index = 0; index < values.length; index++) {
      final value = values[index];
      final barHeight = math
          .max(2.0, value * size.height * (mirrored ? 0.44 : 0.92))
          .toDouble();
      final left = index * (barWidth + gap);
      final top =
          mirrored ? size.height / 2 - barHeight : size.height - barHeight;
      paint.color = style == VisualizerStyle.gradient
          ? Color.lerp(color, Colors.cyanAccent, index / values.length)!
          : color;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, barWidth, barHeight),
        Radius.circular(style == VisualizerStyle.rounded ? barWidth : 1),
      );
      canvas.drawRRect(rect, paint);
      if (mirrored) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, size.height / 2, barWidth, barHeight),
            Radius.circular(style == VisualizerStyle.rounded ? barWidth : 1),
          ),
          paint,
        );
      }
    }
  }

  List<double> _spectrumValues() {
    final data = fft;
    if (data == null || data.length < 6) {
      return const <double>[];
    }
    final bins = (data.length - 2) ~/ 2;
    final values = <double>[];
    for (var band = 0; band < barCount; band++) {
      final start = math.max(1, (math.pow(bins, band / barCount)).floor());
      final end =
          math.max(start + 1, (math.pow(bins, (band + 1) / barCount)).ceil());
      var peak = 0.0;
      for (var bin = start; bin < end && bin < bins; bin++) {
        final offset = bin * 2;
        final real = _signed(data[offset]);
        final imaginary = _signed(data[offset + 1]);
        peak = math.max(peak, math.sqrt(real * real + imaginary * imaginary));
      }
      final normalized = (math.log(1 + peak) / math.log(129) * _gain)
          .clamp(0.0, 1.0)
          .toDouble();
      values.add(normalized);
    }
    return values;
  }

  void _paintWaveform(Canvas canvas, Size size) {
    final data = waveform;
    if (data == null || data.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (style == VisualizerStyle.waveformGradient) {
      paint.shader = LinearGradient(
        colors: [color, Colors.cyanAccent, color],
      ).createShader(Offset.zero & size);
    }
    canvas.drawPath(_waveformPath(data, size, mirrored: false), paint);
    if (style == VisualizerStyle.waveformMirrored) {
      canvas.drawPath(_waveformPath(data, size, mirrored: true), paint);
    }
  }

  Path _waveformPath(
    Uint8List data,
    Size size, {
    required bool mirrored,
  }) {
    final path = Path();
    for (var index = 0; index < data.length; index++) {
      final x = size.width * index / math.max(1, data.length - 1);
      final sample = (data[index] - 128) / 128;
      final amplitude =
          sample * size.height * 0.46 * _gain.clamp(0.5, 1.5).toDouble();
      final y = size.height / 2 + (mirrored ? amplitude : -amplitude);
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    return path;
  }

  int _signed(int value) => value > 127 ? value - 256 : value;

  @override
  bool shouldRepaint(covariant _SpectrumPainter oldDelegate) =>
      fft != oldDelegate.fft ||
      waveform != oldDelegate.waveform ||
      style != oldDelegate.style ||
      sensitivity != oldDelegate.sensitivity ||
      color != oldDelegate.color;
}

class _VisualizerBackdrop extends StatelessWidget {
  const _VisualizerBackdrop({
    required this.artwork,
    required this.accent,
    required this.enabled,
  });

  final Uint8List? artwork;
  final Color accent;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final visualizer = AudioVisualizerService.instance;
    return StreamBuilder<VisualizerFrame>(
      stream: visualizer.frames,
      initialData: visualizer.latestFrame,
      builder: (context, snapshot) {
        final intensity = _frameIntensity(snapshot.data?.fft ?? Uint8List(0));
        return Stack(
          fit: StackFit.expand,
          children: [
            if (enabled && artwork != null)
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: Image.memory(artwork!, fit: BoxFit.cover),
              )
            else
              const ColoredBox(color: Color(0xFF090B16)),
            ColoredBox(
              color: Colors.black.withValues(alpha: enabled ? .57 : .82),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 100),
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -.2),
                  radius: 1.2 + intensity * .12,
                  colors: [
                    accent.withValues(alpha: .32 + intensity * .2),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  double _frameIntensity(Uint8List fft) {
    if (fft.length < 6) return 0;
    var sum = 0.0;
    final bins = (fft.length - 2) ~/ 2;
    final count = math.min(bins, 24);
    for (var bin = 1; bin < count; bin++) {
      final real = fft[bin * 2] > 127 ? fft[bin * 2] - 256 : fft[bin * 2];
      final imaginary =
          fft[bin * 2 + 1] > 127 ? fft[bin * 2 + 1] - 256 : fft[bin * 2 + 1];
      sum += math.sqrt(real * real + imaginary * imaginary);
    }
    return (sum / (count * 128)).clamp(0.0, 1.0).toDouble();
  }
}
