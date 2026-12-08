import 'package:flutter/services.dart';

class MediaActionsService {
  MediaActionsService._();

  static final MediaActionsService instance = MediaActionsService._();

  static const MethodChannel _channel =
      MethodChannel('com.emuplayer.app/media_actions');

  Future<void> shareSong({
    required int id,
    required String? uri,
    required String title,
  }) =>
      _channel.invokeMethod<void>('shareSong', {
        'id': id,
        'uri': uri,
        'title': title,
      });

  Future<bool> renameSong({
    required int id,
    required String? uri,
    required String title,
  }) async {
    final renamed = await _channel.invokeMethod<bool>('renameSong', {
      'id': id,
      'uri': uri,
      'title': title,
    });
    if (renamed == null) {
      throw StateError('Android did not return the rename result.');
    }
    return renamed;
  }

  Future<bool> deleteSong({
    required int id,
    required String? uri,
  }) async {
    final deleted = await _channel.invokeMethod<bool>('deleteSong', {
      'id': id,
      'uri': uri,
    });
    if (deleted == null) {
      throw StateError('Android did not return the delete result.');
    }
    return deleted;
  }
}
