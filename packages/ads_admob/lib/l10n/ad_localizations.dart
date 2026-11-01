import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'ad_localizations_en.dart';
import 'ad_localizations_pl.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AdLocalizations
/// returned by `AdLocalizations.of(context)`.
///
/// Applications need to include `AdLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/ad_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AdLocalizations.localizationsDelegates,
///   supportedLocales: AdLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AdLocalizations.supportedLocales
/// property.
abstract class AdLocalizations {
  AdLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AdLocalizations of(BuildContext context) {
    return Localizations.of<AdLocalizations>(context, AdLocalizations)!;
  }

  static const LocalizationsDelegate<AdLocalizations> delegate =
      _AdLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('pl'),
  ];

  /// The label on every ad card; AdMob requires it.
  ///
  /// In en, this message translates to:
  /// **'Ad'**
  String get adBadge;

  /// The link under the dashboard's ad that starts a rewarded ad.
  ///
  /// In en, this message translates to:
  /// **'Watch a short ad to hide ads for 24 h'**
  String get adsHideFor24hLink;

  /// The message after a rewarded ad; day is tomorrow when the time falls on the next day.
  ///
  /// In en, this message translates to:
  /// **'{day, select, tomorrow{Ads hidden until tomorrow, {time}.} other{Ads hidden until {time}.}}'**
  String adsHiddenUntil(String day, String time);

  /// No description provided for @adsRewardUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No ad is available right now. Try again later.'**
  String get adsRewardUnavailable;

  /// The settings section about ads.
  ///
  /// In en, this message translates to:
  /// **'Ads'**
  String get adsSection;

  /// No description provided for @adsHideFor24h.
  ///
  /// In en, this message translates to:
  /// **'Hide ads for 24 h'**
  String get adsHideFor24h;

  /// No description provided for @adsHideFor24hHint.
  ///
  /// In en, this message translates to:
  /// **'One short rewarded ad hides the others for 24 hours.'**
  String get adsHideFor24hHint;

  /// No description provided for @adsHiddenTitle.
  ///
  /// In en, this message translates to:
  /// **'{day, select, tomorrow{Ads hidden until tomorrow, {time}} other{Ads hidden until {time}}}'**
  String adsHiddenTitle(String day, String time);

  /// No description provided for @adsHiddenHint.
  ///
  /// In en, this message translates to:
  /// **'Ads return on their own after that.'**
  String get adsHiddenHint;

  /// No description provided for @adsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Ad privacy'**
  String get adsPrivacy;

  /// No description provided for @adsPrivacyHint.
  ///
  /// In en, this message translates to:
  /// **'Consent to personalised ads'**
  String get adsPrivacyHint;
}

class _AdLocalizationsDelegate extends LocalizationsDelegate<AdLocalizations> {
  const _AdLocalizationsDelegate();

  @override
  Future<AdLocalizations> load(Locale locale) {
    return SynchronousFuture<AdLocalizations>(lookupAdLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'pl'].contains(locale.languageCode);

  @override
  bool shouldReload(_AdLocalizationsDelegate old) => false;
}

AdLocalizations lookupAdLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AdLocalizationsEn();
    case 'pl':
      return AdLocalizationsPl();
  }

  throw FlutterError(
    'AdLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
