import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../services/ringtone_service.dart';
import '../widgets/emu_brand_title.dart';
import '../widgets/responsive_layout.dart';

class RingtoneTrimScreen extends StatefulWidget {
  final String path;
  final String title;
  final String artist;
  final Duration duration;

  const RingtoneTrimScreen({
    super.key,
    required this.path,
    required this.title,
    required this.artist,
    required this.duration,
  });

  @override
  State<RingtoneTrimScreen> createState() => _RingtoneTrimScreenState();
}

class _RingtoneTrimScreenState extends State<RingtoneTrimScreen>
    with WidgetsBindingObserver {
  static const double _maxRingtoneSeconds = 30;

  final RingtoneService _ringtoneService = RingtoneService.instance;
  AudioPlayer? _previewPlayer;
  StreamSubscription<Duration>? _positionSubscription;

  Duration? _duration;
  Duration _position = Duration.zero;
  RangeValues _selection = const RangeValues(0, 1);
  bool _loading = true;
  bool _playing = false;
  bool _previewLoading = false;
  bool _previewLoaded = false;
  bool _saving = false;
  bool _endingPreview = false;
  bool _canWriteSettings = false;
  bool _hasStoragePermission = true;
  String? _message;

  double get _totalSeconds => (_duration?.inMilliseconds ?? 0) / 1000;
  double get _selectedSeconds => _selection.end - _selection.start;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadTrack());
    unawaited(_refreshPermissions());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshPermissions());
    }
  }

  Future<void> _loadTrack() async {
    final duration = widget.duration;
    if (duration <= Duration.zero) {
      if (!mounted) return;
      setState(() {
        _message = 'This audio file has no playable duration.';
        _loading = false;
      });
      return;
    }

    final seconds = duration.inMilliseconds / 1000;
    if (!mounted) return;
    setState(() {
      _duration = duration;
      _selection = RangeValues(0, math.min(seconds, _maxRingtoneSeconds));
      _loading = false;
    });
  }

  Future<void> _refreshPermissions() async {
    try {
      final canWriteSettings = await _ringtoneService.canWriteSettings();
      final hasStoragePermission =
          await _ringtoneService.hasStoragePermission();
      if (!mounted) return;
      setState(() {
        _canWriteSettings = canWriteSettings;
        _hasStoragePermission = hasStoragePermission;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Could not check ringtone permissions: $e');
    }
  }

  void _onPosition(Duration position) {
    if (!mounted) return;
    setState(() => _position = position);

    final end = Duration(milliseconds: (_selection.end * 1000).round());
    if (_playing && !_endingPreview && position >= end) {
      unawaited(_finishPreview());
    }
  }

  Future<void> _finishPreview() async {
    _endingPreview = true;
    try {
      final player = _previewPlayer;
      if (player == null) return;
      await player.pause();
      await player.seek(
        Duration(milliseconds: (_selection.start * 1000).round()),
      );
    } finally {
      _endingPreview = false;
      if (mounted) setState(() => _playing = false);
    }
  }

  Future<void> _togglePreview() async {
    if (_playing) {
      final player = _previewPlayer;
      if (player == null) return;
      await player.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }

    if (_previewLoading || _saving) return;
    setState(() => _previewLoading = true);
    try {
      final player = await _ensurePreviewPlayer();
      final start = Duration(milliseconds: (_selection.start * 1000).round());
      final end = Duration(milliseconds: (_selection.end * 1000).round());
      if (player.position < start || player.position >= end) {
        await player.seek(start);
      }
      if (mounted) setState(() => _playing = true);
      await player.play();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _playing = false;
        _message = 'Could not preview this segment: $e';
      });
    } finally {
      if (mounted) setState(() => _previewLoading = false);
    }
  }

  Future<AudioPlayer> _ensurePreviewPlayer() async {
    var player = _previewPlayer;
    if (player == null) {
      player = AudioPlayer();
      _previewPlayer = player;
      _positionSubscription = player.positionStream.listen(_onPosition);
    }

    if (!_previewLoaded) {
      await player.setAudioSource(
        AudioSource.file(
          widget.path,
          tag: MediaItem(
            id: widget.path,
            title: widget.title,
            artist: widget.artist,
          ),
        ),
      );
      _previewLoaded = true;
    }
    return player;
  }

  Future<void> _releasePreviewPlayer() async {
    final player = _previewPlayer;
    _previewPlayer = null;
    _previewLoaded = false;

    final subscription = _positionSubscription;
    _positionSubscription = null;
    await subscription?.cancel();
    if (player != null) await player.dispose();
  }

  void _changeSelection(RangeValues values) {
    final maxLength = math.min(_maxRingtoneSeconds, _totalSeconds);
    var start = values.start;
    var end = values.end;

    if (end - start > maxLength) {
      final startMoved =
          (start - _selection.start).abs() > (end - _selection.end).abs();
      if (startMoved) {
        end = math.min(_totalSeconds, start + maxLength);
      } else {
        start = math.max(0, end - maxLength);
      }
    }

    if (_playing) unawaited(_previewPlayer?.pause() ?? Future<void>.value());
    setState(() {
      _selection = RangeValues(start, end);
      _playing = false;
      _message = null;
    });
  }

  Future<void> _openWriteSettings() async {
    try {
      await _ringtoneService.openWriteSettings();
      if (mounted) {
        setState(() {
          _message =
              'Allow Emu Player to modify system settings, then return here.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Could not open system settings: $e');
    }
  }

  Future<void> _requestStoragePermission() async {
    try {
      await _ringtoneService.requestStoragePermission();
      await _refreshPermissions();
      if (mounted && !_hasStoragePermission) {
        setState(() {
          _message = 'Grant storage access, then tap Set as ringtone again.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Could not request storage access: $e');
    }
  }

  Future<void> _setAsRingtone() async {
    if (_saving || _previewLoading) return;
    if (_selectedSeconds < 1) {
      setState(() => _message = 'Select at least one second of audio.');
      return;
    }

    setState(() {
      _saving = true;
      _message = null;
    });

    try {
      if (!await _ringtoneService.canWriteSettings()) {
        await _ringtoneService.openWriteSettings();
        if (mounted) {
          setState(() {
            _message =
                'Allow Emu Player to modify system settings, then return and tap Set as ringtone again.';
          });
        }
        return;
      }

      if (!await _ringtoneService.hasStoragePermission()) {
        await _ringtoneService.requestStoragePermission();
        if (mounted) {
          setState(() {
            _message = 'Grant storage access, then tap Set as ringtone again.';
          });
        }
        return;
      }

      if (_previewPlayer != null) {
        await _releasePreviewPlayer();
      }
      if (mounted) {
        setState(() {
          _playing = false;
          _message = 'Trimming the selected audio segment...';
        });
      }

      final trimmedPath = await _ringtoneService.trimAudio(
        inputPath: widget.path,
        startMilliseconds: (_selection.start * 1000).round(),
        endMilliseconds: (_selection.end * 1000).round(),
      );
      if (mounted) {
        setState(() => _message = 'Saving the ringtone to your device...');
      }
      await _ringtoneService.setRingtone(
        path: trimmedPath,
        title: widget.title,
      );

      if (!mounted) return;
      setState(() => _message = 'Ringtone set successfully.');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${widget.title}" is now your ringtone.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Could not set ringtone: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _formatTime(Duration duration) {
    final totalSeconds = duration.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final minuteText = minutes.toString().padLeft(2, '0');
    final secondText = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minuteText:$secondText';
    }
    return '$minuteText:$secondText';
  }

  String _formatSeconds(double seconds) =>
      _formatTime(Duration(milliseconds: (seconds * 1000).round()));

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final subscription = _positionSubscription;
    if (subscription != null) unawaited(subscription.cancel());
    final player = _previewPlayer;
    if (player != null) unawaited(player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = _duration;
    final ready = !_loading && duration != null;

    return Scaffold(
      appBar: AppBar(
        title: const EmuBrandTitle(screenTitle: 'Set as ringtone'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : !ready
              ? _messageView()
              : ListView(
                  padding: responsivePagePadding(
                    context,
                    left: 20,
                    top: 20,
                    right: 20,
                    bottom: 20,
                  ),
                  children: [
                    Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.artist,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 28),
                    Row(
                      children: [
                        const Icon(Icons.content_cut),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Choose a segment (up to 30 seconds)',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    RangeSlider(
                      min: 0,
                      max: _totalSeconds,
                      divisions: duration.inSeconds.clamp(1, 10000).toInt(),
                      values: _selection,
                      labels: RangeLabels(
                        _formatSeconds(_selection.start),
                        _formatSeconds(_selection.end),
                      ),
                      onChanged: _saving ? null : _changeSelection,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Start ${_formatSeconds(_selection.start)}'),
                        Text('End ${_formatSeconds(_selection.end)}'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    LinearProgressIndicator(
                      value: duration.inMilliseconds <= 0
                          ? 0
                          : (_position.inMilliseconds / duration.inMilliseconds)
                              .clamp(0.0, 1.0),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${_formatTime(_position)} / ${_formatTime(duration)}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _togglePreview,
                      icon: _previewLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(_playing ? Icons.pause : Icons.play_arrow),
                      label: Text(
                        _previewLoading
                            ? 'Loading preview...'
                            : _playing
                                ? 'Pause preview'
                                : 'Preview segment',
                      ),
                    ),
                    if (!_canWriteSettings) ...[
                      const SizedBox(height: 18),
                      _permissionNotice(
                        'Allow Emu Player to modify system settings to set your ringtone.',
                        'Open settings',
                        _openWriteSettings,
                      ),
                    ],
                    if (!_hasStoragePermission) ...[
                      const SizedBox(height: 12),
                      _permissionNotice(
                        'Storage access is needed on this Android version.',
                        'Grant access',
                        _requestStoragePermission,
                      ),
                    ],
                    if (_message != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        _message!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _message!.startsWith('Could not')
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed:
                          _saving || _previewLoading ? null : _setAsRingtone,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.notifications_active_outlined),
                      label: Text(
                        _saving ? 'Preparing ringtone...' : 'Set as ringtone',
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _messageView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          _message ?? 'Could not load this audio file.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _permissionNotice(
    String message,
    String buttonLabel,
    VoidCallback onPressed,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _saving ? null : onPressed,
              child: Text(buttonLabel),
            ),
          ],
        ),
      ),
    );
  }
}
