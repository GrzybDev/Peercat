import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/features/sessions/speed_history.dart';

void main() {
  test('sums the bytes downloaded per clock hour from minute averages and '
      'leaves hours without samples empty', () {
    final history = SpeedHistory();
    final start = DateTime(2026, 10, 20, 9, 58);
    // Two minutes at 1 MB/s before ten, then ten seconds at 2 MB/s after.
    for (final (offset, rate) in [
      (0, 1000000),
      (30, 1000000),
      (60, 1000000),
      (90, 1000000),
      (120, 2000000),
    ]) {
      history.add((
        at: start.add(Duration(seconds: offset)),
        down: rate,
        up: 0,
      ));
    }

    final hours = history.downloadedPerHour(
      DateTime(2026, 10, 20, 10, 0, 10),
      hours: 3,
    );

    expect(hours, [null, 120000000, 20000000]);
  });
}
