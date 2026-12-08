import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AndroidIntegrationService {
  AndroidIntegrationService._();

  static final AndroidIntegrationService instance =
      AndroidIntegrationService._();
  static const MethodChannel _channel =
      MethodChannel('com.emuplayer.app/android_integration');

  bool get isSupported => !kIsWeb && Platform.isAndroid;

  Future<bool> notificationPermissionGranted() async {
    if (!isSupported) return false;
    return await _channel.invokeMethod<bool>('notificationPermissionGranted') ??
        false;
  }

  Future<bool> requestNotificationPermission() async {
    if (!isSupported) return false;
    return await _channel.invokeMethod<bool>('requestNotificationPermission') ??
        false;
  }

  Future<void> openNotificationSettings() async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>('openNotificationSettings');
  }

  Future<bool> pinMusicWidget() async {
    if (!isSupported) return false;
    return await _channel.invokeMethod<bool>('pinMusicWidget') ?? false;
  }

  Future<void> updateWidget({
    required String title,
    required String artist,
    required Uint8List? artwork,
    required bool playing,
  }) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('updateWidget', <String, Object?>{
        'title': title,
        'artist': artist,
        'artwork': artwork,
        'playing': playing,
      });
    } on PlatformException catch (error) {
      debugPrint('Could not update music widget: ${error.message}');
    }
  }

  Future<void> updateWidgetPlaying(bool playing) async {
    await updateWidgetPlayback(
      playing: playing,
      position: Duration.zero,
      duration: Duration.zero,
    );
  }

  Future<void> updateWidgetPlayback({
    required bool playing,
    required Duration position,
    required Duration duration,
  }) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>(
        'updateWidgetPlaying',
        <String, Object>{
          'playing': playing,
          'positionMs': position.inMilliseconds,
          'durationMs': duration.inMilliseconds,
        },
      );
    } on PlatformException catch (error) {
      debugPrint(
          'Could not update music widget playback state: ${error.message}');
    }
  }
}
