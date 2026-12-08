import 'package:flutter/services.dart';

class RingtoneService {
  RingtoneService._();

  static final RingtoneService instance = RingtoneService._();

  static const MethodChannel _channel =
      MethodChannel('com.emuplayer.app/ringtone');

  Future<bool> canWriteSettings() async {
    final granted = await _channel.invokeMethod<bool>('canWriteSettings');
    if (granted == null) {
      throw StateError('Android did not return the system-settings permission.');
    }
    return granted;
  }

  Future<void> openWriteSettings() =>
      _channel.invokeMethod<void>('openWriteSettings');

  Future<bool> hasStoragePermission() async {
    final granted = await _channel.invokeMethod<bool>('hasStoragePermission');
    if (granted == null) {
      throw StateError('Android did not return the storage permission.');
    }
    return granted;
  }

  Future<bool> requestStoragePermission() async {
    final granted =
        await _channel.invokeMethod<bool>('requestStoragePermission');
    if (granted == null) {
      throw StateError('Android did not return the storage permission result.');
    }
    return granted;
  }

  Future<String> trimAudio({
    required String inputPath,
    required int startMilliseconds,
    required int endMilliseconds,
  }) async {
    final path = await _channel.invokeMethod<String>('trimAudio', {
      'inputPath': inputPath,
      'startMs': startMilliseconds,
      'endMs': endMilliseconds,
    });
    if (path == null || path.isEmpty) {
      throw StateError('Android did not create the trimmed ringtone file.');
    }
    return path;
  }

  Future<void> setRingtone({
    required String path,
    required String title,
  }) =>
      _channel.invokeMethod<void>('setRingtone', {
        'path': path,
        'title': title,
      });
}
