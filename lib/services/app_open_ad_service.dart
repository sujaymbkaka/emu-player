import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../ads/ad_unit_ids.dart';
import 'ad_mob_initialization.dart';
import 'full_screen_ad_coordinator.dart';

class AppOpenAdService {
  static AppOpenAd? _appOpenAd;
  static bool _isLoading = false;
  static bool _isShowing = false;
  static DateTime? _loadedAt;
  static DateTime? _lastShownAt;
  static Timer? _retryTimer;
  static bool _isForegrounded = false;
  static bool Function()? _canShowWhileForegrounded;

  static void onAppResumed({required bool Function() canShow}) {
    _isForegrounded = true;
    _canShowWhileForegrounded = canShow;
    showIfAvailable(playbackActive: !canShow());
  }

  static void onAppPaused() {
    _isForegrounded = false;
  }

  static Future<void> load() async {
    if (_isLoading || _appOpenAd != null) return;

    _isLoading = true;
    try {
      await AdMobInitialization.initialize();
      AppOpenAd.load(
        adUnitId: AdUnitIds.appOpen,
        request: const AdRequest(),
        adLoadCallback: AppOpenAdLoadCallback(
          onAdLoaded: (ad) {
            _appOpenAd = ad;
            _loadedAt = DateTime.now();
            _isLoading = false;
            if (_isForegrounded) {
              final canShow = _canShowWhileForegrounded;
              showIfAvailable(playbackActive: canShow == null || !canShow());
            }
          },
          onAdFailedToLoad: (error) {
            debugPrint('App open ad failed to load: $error');
            _isLoading = false;
            _scheduleReload();
          },
        ),
      );
    } catch (error, stackTrace) {
      _isLoading = false;
      debugPrint('App open ad setup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      _scheduleReload();
    }
  }

  static void showIfAvailable({required bool playbackActive}) {
    if (playbackActive || _isShowing) return;
    final lastShownAt = _lastShownAt;
    if (lastShownAt != null &&
        DateTime.now().difference(lastShownAt) < const Duration(seconds: 30)) {
      return;
    }

    final ad = _appOpenAd;
    if (ad == null) {
      load();
      return;
    }

    if (_loadedAt == null ||
        DateTime.now().difference(_loadedAt!) > const Duration(hours: 4)) {
      ad.dispose();
      _appOpenAd = null;
      _loadedAt = null;
      load();
      return;
    }

    if (!FullScreenAdCoordinator.acquire()) return;
    _appOpenAd = null;
    _loadedAt = null;
    _isShowing = true;
    _lastShownAt = DateTime.now();
    _isForegrounded = false;

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        _finishShowing(ad);
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('App open ad failed to show: $error');
        _finishShowing(ad);
      },
    );

    try {
      ad.show();
    } catch (error, stackTrace) {
      debugPrint('App open ad show failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      _finishShowing(ad);
    }
  }

  static void _finishShowing(AppOpenAd ad) {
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
    _appOpenAd?.dispose();
    _appOpenAd = null;
    _loadedAt = null;
    _isLoading = false;
    _isForegrounded = false;
    _canShowWhileForegrounded = null;
  }
}
