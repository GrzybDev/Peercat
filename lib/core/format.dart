import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// A number with its unit, kept apart so screens can set them differently.
typedef Measure = ({String value, String unit});

/// Formats sizes, speeds, times and percentages in the user's language.
///
/// Sizes and speeds use decimal units, as Transmission and JDownloader
/// report them by default.
final class Formats {
  /// Creates the formats for a language.
  ///
  /// [locale] the language's locale name, such as `pl`.
  /// [_strings] the texts of the language.
  new(String locale, this._strings)
    : _one = NumberFormat('0.0', locale),
      _whole = NumberFormat('#,##0', locale),
      _two = NumberFormat('0.00', locale),
      _exact = NumberFormat('0.######', locale),
      _locale = locale;

  /// The formats of the language around [context].
  ///
  /// [context] a context under the app's localisations.
  factory of(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final cached = _cache;
    if (cached != null && cached.$1 == locale) return cached.$2;
    final formats = Formats(locale, strings);
    _cache = (locale, formats);
    return formats;
  }

  static (String, Formats)? _cache;

  static const _sizeUnits = ['B', 'kB', 'MB', 'GB', 'TB', 'PB'];

  final AppLocalizations _strings;
  final NumberFormat _one;
  final NumberFormat _whole;
  final NumberFormat _two;
  final NumberFormat _exact;
  final String _locale;
  // Date formats need the localisations' data, which the tray and
  // notifications may not have loaded when they format a speed.
  late final DateFormat _time = DateFormat.Hm(_locale);
  late final DateFormat _date = DateFormat.yMd(_locale);
  late final DateFormat _weekday = DateFormat.EEEE(_locale);

  /// A size such as "5.9 GB".
  ///
  /// [bytes] the size in bytes.
  String bytes(int bytes) => _join(bytesMeasure(bytes));

  /// A size with its unit apart.
  ///
  /// [bytes] the size in bytes.
  Measure bytesMeasure(int bytes) {
    if (bytes < 1000) return (value: '$bytes', unit: _sizeUnits.first);
    final exponent = min(
      (log(bytes) / ln10 / 3).floor(),
      _sizeUnits.length - 1,
    );
    final value = bytes / pow(1000, exponent);
    // Gigabytes and above keep a decimal longer, as their steps are large.
    final decimal = value < (exponent >= 3 ? 100 : 10);
    return (
      value: decimal ? _one.format(_floor(value)) : _whole.format(value),
      unit: _sizeUnits[exponent],
    );
  }

  /// "3.6 of 5.9 GB" with the unit given once when both share it.
  ///
  /// [done] the bytes done.
  /// [total] the bytes in total.
  String bytesOf(int done, int total) {
    final first = bytesMeasure(done);
    final second = bytesMeasure(total);
    return first.unit == second.unit
        ? _strings.amountOf(first.value, _join(second))
        : _strings.amountOf(_join(first), _join(second));
  }

  /// A speed such as "11.4 MB/s".
  ///
  /// [bytesPerSecond] the speed.
  String speed(int bytesPerSecond) => _join(speedMeasure(bytesPerSecond));

  /// A speed with its unit apart, in megabytes per second from one up.
  ///
  /// [bytesPerSecond] the speed.
  Measure speedMeasure(int bytesPerSecond) {
    if (bytesPerSecond < 1000000) {
      return (
        value: _whole.format((bytesPerSecond / 1000).round()),
        unit: 'kB/s',
      );
    }
    final megabytes = bytesPerSecond / 1000000;
    return (
      value: megabytes < 100
          ? _one.format(_floor(megabytes))
          : _whole.format(megabytes),
      unit: 'MB/s',
    );
  }

  /// A speed as megabytes per second without the unit, for compact places
  /// next to a shared unit.
  ///
  /// [bytesPerSecond] the speed.
  String megabytes(int bytesPerSecond) {
    final value = bytesPerSecond / 1000000;
    if (bytesPerSecond == 0) return '0';
    return value < 100 ? _one.format(_floor(value)) : _whole.format(value);
  }

  /// The labels of a speed chart's scale: the top with its unit and the
  /// middle in the same unit without it, both without a decimal when the step
  /// is round.
  ///
  /// [top] the speed at the top of the scale.
  ({String top, String half}) speedScale(int top) {
    final half = top ~/ 2;
    return (
      top: _round(speed(top)),
      half: _round(top < 1000000 ? speedMeasure(half).value : megabytes(half)),
    );
  }

  static String _round(String text) =>
      text.replaceFirst(RegExp(r'[,.]0(?=\s|$)'), '');

  /// A speed as exact megabytes per second without grouping, to be edited
  /// and read back unchanged.
  ///
  /// [bytesPerSecond] the speed.
  String exactMegabytes(int bytesPerSecond) =>
      _exact.format(bytesPerSecond / 1000000);

  /// A share such as "61%", rounded down so 99.9% never shows as 100%.
  ///
  /// [fraction] the share from 0 to 1.
  String percent(double fraction) =>
      _strings.percent((fraction.clamp(0, 1) * 100).floor());

  /// A share ratio such as "2.41", or "∞" when nothing was downloaded.
  ///
  /// [ratio] the ratio.
  String ratio(double ratio) =>
      ratio.isInfinite ? '∞' : _two.format((ratio * 100).floor() / 100);

  /// A count such as "1,862".
  ///
  /// [count] the number.
  String count(int count) => _whole.format(count);

  /// A time left such as "3 min" or "2 h 5 min".
  ///
  /// [duration] the time.
  String duration(Duration duration) {
    final seconds = duration.inSeconds;
    if (seconds < 60) return _strings.durationSeconds(max(seconds, 0));
    final minutes = duration.inMinutes;
    if (minutes < 60) return _strings.durationMinutes(minutes);
    final hours = duration.inHours;
    if (hours < 24) {
      final rest = minutes % 60;
      return rest == 0
          ? _strings.durationHours(hours)
          : _strings.durationHoursMinutes(hours, rest);
    }
    final days = duration.inDays;
    final rest = hours % 24;
    return rest == 0
        ? _strings.durationDays(days)
        : _strings.durationDaysHours(days, rest);
  }

  /// A countdown such as "02:14".
  ///
  /// [duration] the time left.
  String countdown(Duration duration) {
    final seconds = max(duration.inSeconds, 0);
    final minutes = seconds ~/ 60;
    return '${'$minutes'.padLeft(2, '0')}:'
        '${'${seconds % 60}'.padLeft(2, '0')}';
  }

  /// A moment relative to now: "now", "3 min ago", "today 01:12",
  /// "yesterday 22:40" or a date.
  ///
  /// [moment] the moment.
  /// [now] the current time.
  String ago(DateTime moment, DateTime now) {
    final local = moment.toLocal();
    final difference = now.difference(moment);
    if (difference.inSeconds < 45) return _strings.agoNow;
    if (difference.inMinutes < 60) {
      return _strings.agoMinutes(max(difference.inMinutes, 1));
    }
    final today = _day(now.toLocal());
    final day = _day(local);
    if (day == today) return _strings.agoToday(_time.format(local));
    if (today.difference(day).inDays == 1) {
      return _strings.agoYesterday(_time.format(local));
    }
    return date(moment);
  }

  /// A moment as the settings ask: relative to now, or as a full date.
  ///
  /// [moment] the moment.
  /// [now] the current time.
  /// [relative] whether it is told relative to now.
  String moment(DateTime moment, DateTime now, {required bool relative}) =>
      relative ? ago(moment, now) : date(moment);

  /// A full date and time such as "10/19/2026, 09:03".
  ///
  /// [moment] the moment.
  String date(DateTime moment) {
    final local = moment.toLocal();
    return _strings.dateTime(_date.format(local), _time.format(local));
  }

  /// A date without the time, such as "12/31/2026".
  ///
  /// [moment] the moment.
  String dayDate(DateTime moment) => _date.format(moment.toLocal());

  /// The full name of the day of a moment, such as "Wednesday".
  ///
  /// [moment] the moment.
  String weekday(DateTime moment) => _weekday.format(moment.toLocal());

  /// A time of day such as "09:03".
  ///
  /// [moment] the moment.
  String time(DateTime moment) => _time.format(moment.toLocal());

  /// A time of day such as "01:00", given as the time after midnight.
  ///
  /// [sinceMidnight] the time after midnight.
  String timeOfDay(Duration sinceMidnight) =>
      _time.format(DateTime(2000).add(sinceMidnight));

  // A UTC date, as a local day with a clock change is not 24 hours long.
  static DateTime _day(DateTime moment) =>
      DateTime.utc(moment.year, moment.month, moment.day);

  // Truncation keeps 9,96 from showing as 10,0 of a limit not reached.
  static double _floor(double value) => (value * 10).floor() / 10;

  // A no-break space keeps a number on the line of its unit.
  static String _join(Measure measure) => '${measure.value} ${measure.unit}';
}
