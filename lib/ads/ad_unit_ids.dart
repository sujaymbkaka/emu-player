import 'package:flutter/foundation.dart';

class AdUnitIds {
  AdUnitIds._();

  static const _testInterstitial = 'ca-app-pub-3940256099942544/1033173712';
  static const _testAppOpen = 'ca-app-pub-3940256099942544/9257395921';

  static String get interstitial => kReleaseMode
      ? 'ca-app-pub-9199160132803533/6733983519'
      : _testInterstitial;
  static String get appOpen => kReleaseMode
      ? 'ca-app-pub-9199160132803533/6542411829'
      : _testAppOpen;
}
