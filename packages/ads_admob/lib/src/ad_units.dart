import 'package:peercat_ads/src/ad_slot.dart';

// The release build names AdMob's real units in build arguments; every other
// build serves Google's test ads, which are safe to click.
const _testNative = 'ca-app-pub-3940256099942544/2247696110';

/// The native ad unit of [placement].
///
/// [placement] the screen the ad is on.
String nativeUnit(AdPlacement placement) => switch (placement) {
  .dashboard => const String.fromEnvironment(
    'PEERCAT_AD_DASHBOARD',
    defaultValue: _testNative,
  ),
  .stats => const String.fromEnvironment(
    'PEERCAT_AD_STATS',
    defaultValue: _testNative,
  ),
  .serverStats => const String.fromEnvironment(
    'PEERCAT_AD_SERVER_STATS',
    defaultValue: _testNative,
  ),
};

/// The banner unit that fills a place when no native ad comes.
const bannerUnit = String.fromEnvironment(
  'PEERCAT_AD_BANNER',
  defaultValue: 'ca-app-pub-3940256099942544/9214589741',
);

/// The rewarded unit that hides ads for a day.
const rewardedUnit = String.fromEnvironment(
  'PEERCAT_AD_REWARDED',
  defaultValue: 'ca-app-pub-3940256099942544/5224354917',
);
