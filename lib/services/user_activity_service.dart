import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class UserActivityService {
  UserActivityService._();

  static Timer? _heartbeat;
  static bool _recording = false;
  static DateTime? _retryAfter;

  static void start() {
    if (Supabase.instance.client.auth.currentUser == null ||
        _heartbeat != null) {
      return;
    }
    unawaited(recordNow());
    _heartbeat = Timer.periodic(
      const Duration(seconds: 45),
      (_) => unawaited(recordNow()),
    );
  }

  static void stop() {
    _heartbeat?.cancel();
    _heartbeat = null;
  }

  static Future<void> recordNow() async {
    final retryAfter = _retryAfter;
    if (_recording ||
        (retryAfter != null && DateTime.now().isBefore(retryAfter)) ||
        Supabase.instance.client.auth.currentUser == null) {
      return;
    }
    _recording = true;
    try {
      await Supabase.instance.client.rpc('record_user_activity');
      _retryAfter = null;
    } catch (error) {
      _retryAfter = DateTime.now().add(const Duration(minutes: 5));
      debugPrint('Could not update user activity: $error');
    } finally {
      _recording = false;
    }
  }
}
