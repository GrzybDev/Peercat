import 'dart:collection';
import 'dart:math';

import 'package:flutter/foundation.dart';

/// The speeds of a server at one moment, in bytes per second.
typedef SpeedSample = ({DateTime at, int down, int up});

/// The speeds a server reported while Peercat was connected: every poll of
/// the last ten minutes and one average per minute for the last day, in
/// bounded rings.
///
/// Servers keep no history of their own, so time without a connection has
/// no samples.
class SpeedHistory extends ChangeNotifier {
  /// How far back every poll is kept.
  static const fineSpan = Duration(minutes: 10);

  /// How far back minute averages are kept.
  static const coarseSpan = Duration(hours: 24);

  // A sample older than this says nothing about later moments, as when the
  // connection was lost in between.
  static const _stale = Duration(minutes: 2);

  final _fine = ListQueue<SpeedSample>();
  final _coarse = ListQueue<SpeedSample>();
  int? _minute;
  int _minuteDown = 0;
  int _minuteUp = 0;
  int _minuteSamples = 0;

  /// The newest sample, if any.
  SpeedSample? get latest => _fine.isEmpty ? null : _fine.last;

  /// Records the speeds of one poll.
  ///
  /// [sample] the poll's time and speeds.
  void add(SpeedSample sample) {
    _fine.add(sample);
    while (sample.at.difference(_fine.first.at) > fineSpan) {
      _fine.removeFirst();
    }
    final minute = sample.at.millisecondsSinceEpoch ~/ 60000;
    if (minute != _minute) _closeMinute();
    _minute = minute;
    _minuteDown += sample.down;
    _minuteUp += sample.up;
    _minuteSamples++;
    notifyListeners();
  }

  /// The samples from [from] on, at poll resolution when they are recent
  /// enough and as minute averages otherwise.
  ///
  /// [from] the oldest moment of interest.
  Iterable<SpeedSample> since(DateTime from) {
    if (_fine.isNotEmpty && !_fine.first.at.isAfter(from)) {
      return _fine.where((sample) => !sample.at.isBefore(from));
    }
    return [..._coarse.where((sample) => !sample.at.isBefore(from)), ..._fine];
  }

  /// The speeds at a moment: the last sample before it, or nothing when that
  /// sample is too old to stand for it.
  ///
  /// [at] the moment.
  SpeedSample? at(DateTime at) {
    SpeedSample? found;
    for (final sample in since(at.subtract(_stale))) {
      if (sample.at.isAfter(at)) break;
      found = sample;
    }
    return found;
  }

  /// The bytes downloaded in each clock hour of the last [hours], oldest
  /// first and the current hour last; an hour without samples is null.
  ///
  /// [now] the current time.
  /// [hours] how many hours.
  List<int?> downloadedPerHour(DateTime now, {int hours = 24}) {
    final buckets = List<int?>.filled(hours, null);
    final current = _hourOf(now);
    void count(DateTime at, int rate, int seconds) {
      final index = hours - 1 - current.difference(_hourOf(at)).inHours;
      if (index < 0 || index >= hours) return;
      buckets[index] = (buckets[index] ?? 0) + rate * seconds;
    }

    for (final sample in _coarse) {
      count(sample.at, sample.down, 60);
    }
    if (_minute case final minute? when _minuteSamples > 0) {
      final start = DateTime.fromMillisecondsSinceEpoch(minute * 60000);
      count(
        start,
        _minuteDown ~/ _minuteSamples,
        now.difference(start).inSeconds.clamp(0, 60),
      );
    }
    return buckets;
  }

  static DateTime _hourOf(DateTime moment) {
    final local = moment.toLocal();
    return DateTime(local.year, local.month, local.day, local.hour);
  }

  void _closeMinute() {
    final minute = _minute;
    if (minute == null || _minuteSamples == 0) return;
    _coarse.add((
      at: DateTime.fromMillisecondsSinceEpoch(minute * 60000),
      down: _minuteDown ~/ _minuteSamples,
      up: _minuteUp ~/ _minuteSamples,
    ));
    final last = _coarse.last.at;
    while (last.difference(_coarse.first.at) > coarseSpan) {
      _coarse.removeFirst();
    }
    _minuteDown = 0;
    _minuteUp = 0;
    _minuteSamples = 0;
  }

  /// Returns the summed speeds of several servers at evenly spaced moments,
  /// for a chart.
  ///
  /// [histories] the servers' histories.
  /// [from] the first moment.
  /// [to] the last moment.
  /// [points] how many moments, at least two.
  static List<SpeedSample> total(
    Iterable<SpeedHistory> histories,
    DateTime from,
    DateTime to, {
    int points = 60,
  }) {
    final step = to.difference(from) ~/ max(points - 1, 1);
    return [
      for (var index = 0; index < points; index++)
        _sumAt(histories, from.add(step * index)),
    ];
  }

  static SpeedSample _sumAt(Iterable<SpeedHistory> histories, DateTime at) {
    var down = 0;
    var up = 0;
    for (final history in histories) {
      final sample = history.at(at);
      down += sample?.down ?? 0;
      up += sample?.up ?? 0;
    }
    return (at: at, down: down, up: up);
  }
}
