// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'ad_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AdLocalizationsEn extends AdLocalizations {
  AdLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get adBadge => 'Ad';

  @override
  String get adsHideFor24hLink => 'Watch a short ad to hide ads for 24 h';

  @override
  String adsHiddenUntil(String day, String time) {
    String _temp0 = intl.Intl.selectLogic(day, {
      'tomorrow': 'Ads hidden until tomorrow, $time.',
      'other': 'Ads hidden until $time.',
    });
    return '$_temp0';
  }

  @override
  String get adsRewardUnavailable =>
      'No ad is available right now. Try again later.';

  @override
  String get adsSection => 'Ads';

  @override
  String get adsHideFor24h => 'Hide ads for 24 h';

  @override
  String get adsHideFor24hHint =>
      'One short rewarded ad hides the others for 24 hours.';

  @override
  String adsHiddenTitle(String day, String time) {
    String _temp0 = intl.Intl.selectLogic(day, {
      'tomorrow': 'Ads hidden until tomorrow, $time',
      'other': 'Ads hidden until $time',
    });
    return '$_temp0';
  }

  @override
  String get adsHiddenHint => 'Ads return on their own after that.';

  @override
  String get adsPrivacy => 'Ad privacy';

  @override
  String get adsPrivacyHint => 'Consent to personalised ads';
}
