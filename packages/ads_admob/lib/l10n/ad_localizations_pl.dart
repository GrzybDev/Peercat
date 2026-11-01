// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'ad_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Polish (`pl`).
class AdLocalizationsPl extends AdLocalizations {
  AdLocalizationsPl([String locale = 'pl']) : super(locale);

  @override
  String get adBadge => 'Reklama';

  @override
  String get adsHideFor24hLink =>
      'Obejrzyj krótką reklamę i ukryj reklamy na 24 h';

  @override
  String adsHiddenUntil(String day, String time) {
    String _temp0 = intl.Intl.selectLogic(day, {
      'tomorrow': 'Reklamy ukryte do jutra, $time.',
      'other': 'Reklamy ukryte do $time.',
    });
    return '$_temp0';
  }

  @override
  String get adsRewardUnavailable =>
      'Teraz nie ma dostępnej reklamy. Spróbuj później.';

  @override
  String get adsSection => 'Reklamy';

  @override
  String get adsHideFor24h => 'Ukryj reklamy na 24 h';

  @override
  String get adsHideFor24hHint =>
      'Jedna krótka reklama z nagrodą ukrywa pozostałe na 24 godziny.';

  @override
  String adsHiddenTitle(String day, String time) {
    String _temp0 = intl.Intl.selectLogic(day, {
      'tomorrow': 'Reklamy ukryte do jutra, $time',
      'other': 'Reklamy ukryte do $time',
    });
    return '$_temp0';
  }

  @override
  String get adsHiddenHint => 'Po tym czasie reklamy wracają same.';

  @override
  String get adsPrivacy => 'Prywatność reklam';

  @override
  String get adsPrivacyHint => 'Zgoda na reklamy spersonalizowane';
}
