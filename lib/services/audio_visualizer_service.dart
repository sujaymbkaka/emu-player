import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../app_theme.dart';
import 'audio_playback_service.dart';

class VisualizerFrame {
  const VisualizerFrame({this.fft, this.waveform});

  final Uint8List? fft;
  final Uint8List? waveform;
}

class AudioVisualizerService {
  AudioVisualizerService._();

  static final AudioVisualizerService instance = AudioVisualizerService._();

  static const MethodChannel _methodChannel =
      MethodChannel('com.emuplayer.app/audio_visualizer');
  static const EventChannel _eventChannel =
      EventChannel('com.emuplayer.app/audio_visualizer_events');

  final StreamController<VisualizerFrame> _frames =
      StreamController<VisualizerFrame>.broadcast();
  final ValueNotifier<String?> error = ValueNotifier<String?>(null);

  Stream<VisualizerFrame> get frames => _frames.stream;

  int _clients = 0;
  Future<bool>? _startFuture;
  StreamSubscription<dynamic>? _eventSubscription;
  StreamSubscription<int?>? _sessionSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  int? _activeSessionId;
  Uint8List? _latestFft;
  Uint8List? _latestWaveform;

  VisualizerFrame? get latestFrame =>
      _latestFft == null && _latestWaveform == null
          ? null
          : VisualizerFrame(fft: _latestFft, waveform: _latestWaveform);

  Future<bool> acquire() async {
    _clients++;
    if (_clients > 1) {
      return error.value == null;
    }
    final running = _startFuture;
    if (running != null) return running;

    final start = _start();
    _startFuture = start;
    try {
      final started = await start;
      if (!started && _clients > 0) _clients--;
      return started;
    } finally {
      if (identical(_startFuture, start)) _startFuture = null;
    }
  }

  Future<bool> _start() async {
    error.value = null;
    if (defaultTargetPlatform != TargetPlatform.android) {
      error.value = 'Live audio capture is available on Android only.';
      return false;
    }
    try {
      final granted =
          await _methodChannel.invokeMethod<bool>('requestCapturePermission') ??
              false;
      if (!granted) {
        error.value =
            'Microphone permission is required for Android audio-session visualization. '
            'The visualizer captures this player session, not microphone audio.';
        return false;
      }
      if (_clients == 0) return false;

      _eventSubscription = _eventChannel.receiveBroadcastStream().listen(
        _onFrame,
        onError: (Object exception) {
          error.value = 'Audio capture stopped: $exception';
        },
      );
      final player = AudioPlaybackService.instance.handler.player;
      _sessionSubscription = player.androidAudioSessionIdStream.listen(
        _setSession,
        onError: (Object exception) {
          error.value = 'Could not read the player audio session: $exception';
        },
      );
      _playerStateSubscription = player.playerStateStream.listen((state) {
        unawaited(_setPlaybackEnabled(state.playing));
      });
      final sessionId = player.androidAudioSessionId;
      if (sessionId != null) await _setSession(sessionId);
      return true;
    } on PlatformException catch (exception) {
      error.value =
          exception.message ?? 'Android audio capture is unavailable.';
      await _stopNative();
      return false;
    } on MissingPluginException {
      error.value = 'This Android build does not provide audio visualization.';
      await _stopNative();
      return false;
    }
  }

  void _onFrame(dynamic event) {
    if (event is! Map<Object?, Object?>) return;
    final fft = event['fft'];
    final waveform = event['waveform'];
    if (fft is Uint8List) _latestFft = fft;
    if (waveform is Uint8List) _latestWaveform = waveform;
    if (_latestFft == null && _latestWaveform == null) return;
    _frames.add(
      VisualizerFrame(fft: _latestFft, waveform: _latestWaveform),
    );
  }

  Future<void> _setSession(int? sessionId) async {
    if (sessionId == null || sessionId <= 0 || sessionId == _activeSessionId) {
      return;
    }
    try {
      await _methodChannel.invokeMethod<void>(
        'startVisualizer',
        <String, Object>{
          'sessionId': sessionId,
          'batterySaver': AppThemeController.instance.batterySaver,
        },
      );
      if (_clients == 0) {
        await _stopNative();
        return;
      }
      _activeSessionId = sessionId;
      error.value = null;
      final player = AudioPlaybackService.instance.handler.player;
      await _setPlaybackEnabled(player.playing);
    } on PlatformException catch (exception) {
      _activeSessionId = null;
      error.value =
          exception.message ?? 'Android audio capture is unavailable.';
    }
  }

  Future<void> _setPlaybackEnabled(bool enabled) async {
    if (_activeSessionId == null) return;
    try {
      await _methodChannel.invokeMethod<void>(
        'setVisualizerPlaying',
        <String, Object>{'playing': enabled},
      );
    } on PlatformException catch (exception) {
      error.value = exception.message ?? 'Could not update audio capture.';
    }
  }

  Future<void> release() async {
    if (_clients == 0) return;
    _clients--;
    if (_clients > 0) return;
    await _eventSubscription?.cancel();
    await _sessionSubscription?.cancel();
    await _playerStateSubscription?.cancel();
    _eventSubscription = null;
    _sessionSubscription = null;
    _playerStateSubscription = null;
    await _stopNative();
    _activeSessionId = null;
    _latestFft = null;
    _latestWaveform = null;
  }

  Future<void> _stopNative() async {
    try {
      await _methodChannel.invokeMethod<void>('stopVisualizer');
    } on PlatformException {
      // Stopping a released native effect is already the desired state.
    } on MissingPluginException {
      // The service is unavailable on unsupported platforms.
    }
  }
}
