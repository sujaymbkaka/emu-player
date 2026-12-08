import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../ads/ad_unit_ids.dart';
import 'ad_mob_initialization.dart';
import 'full_screen_ad_coordinator.dart';

class InterstitialAdService {
  static InterstitialAd? _interstitialAd;
  static bool _isLoading = false;
  static bool _isShowing = false;
  static int _eligibleNavigationCount = 0;
  static DateTime? _lastShownAt;
  static Timer? _retryTimer;

  static Future<void> load() async {
    if (_isLoading || _interstitialAd != null) return;

    _isLoading = true;
    try {
      await AdMobInitialization.initialize();
      InterstitialAd.load(
        adUnitId: AdUnitIds.interstitial,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _interstitialAd = ad;
            _isLoading = false;
          },
          onAdFailedToLoad: (error) {
            debugPrint('Interstitial ad failed to load: $error');
            _isLoading = false;
            _scheduleReload();
          },
        ),
      );
    } catch (error, stackTrace) {
      _isLoading = false;
      debugPrint('Interstitial ad setup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      _scheduleReload();
    }
  }

  /// Called only from non-playback navigation. Four navigations and a
  /// five-minute cooldown are required between interstitials.
  static void onEligibleNavigation({required bool playbackActive}) {
    _eligibleNavigationCount++;
    if (_eligibleNavigationCount < 4 || playbackActive || _isShowing) return;

    final lastShownAt = _lastShownAt;
    if (lastShownAt != null &&
        DateTime.now().difference(lastShownAt) < const Duration(minutes: 5)) {
      return;
    }

    final ad = _interstitialAd;
    if (ad == null) {
      load();
      return;
    }
    if (!FullScreenAdCoordinator.acquire()) return;

    _interstitialAd = null;
    _isShowing = true;
    _eligibleNavigationCount = 0;
    _lastShownAt = DateTime.now();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) => _finishShowing(ad),
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('Interstitial ad failed to show: $error');
        _finishShowing(ad);
      },
    );

    try {
      ad.show();
    } catch (error, stackTrace) {
      debugPrint('Interstitial ad show failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      _finishShowing(ad);
    }
  }

  static void _finishShowing(InterstitialAd ad) {
    _isShowing = false;
    FullScreenAdCoordinator.release();
    ad.dispose();
    load();
  }

  static void _scheduleReload() {
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(seconds: 30), load);
  }

  static void dispose() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _interstitialAd?.dispose();
    _interstitialAd = null;
    _isLoading = false;
  }
}
