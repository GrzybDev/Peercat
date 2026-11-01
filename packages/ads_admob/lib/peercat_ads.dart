/// The places where the Google Play build of Peercat shows ads, filled from
/// Google AdMob; the package without ads has the same names.
library;

import 'package:flutter/widgets.dart';
import 'package:peercat_ads/l10n/ad_localizations.dart';

export 'src/ad_settings.dart' show AdSettings, AdSettingsLayout;
export 'src/ad_slot.dart' show AdPlacement, AdSlot;

/// The texts of the ad widgets.
const List<LocalizationsDelegate<Object?>> adLocalizationsDelegates = [
  AdLocalizations.delegate,
];

/// The build that THIRD-PARTY-NOTICES.md names for components only this
/// build carries: the ads libraries and what they bring.
const adNoticesBuild = 'Google Play';
