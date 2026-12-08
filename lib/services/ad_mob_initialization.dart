import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class AdMobInitialization {
  AdMobInitialization._();

  static Future<void>? _initialization;

  static Future<void> initialize() =>
      _initialization ??= _initializeOnce();

  static Future<void> _initializeOnce() async {
    try {
      await MobileAds.instance.initialize();
    } catch (error, stackTrace) {
      debugPrint('Google Mobile Ads initialization failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }
}
