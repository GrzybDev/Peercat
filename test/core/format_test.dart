import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/l10n/app_localizations.dart';

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  test('a moment of the day before is yesterday, also on the day after the '
      'clocks go forward', () {
    final formats = Formats('en', lookupAppLocalizations(const Locale('en')));
    // The clocks in the EU go forward in the night to Sunday, 29 March 2026.
    final now = DateTime(2026, 3, 30, 9);

    expect(formats.ago(DateTime(2026, 3, 29, 22, 40), now), 'yesterday 22:40');
    expect(
      formats.ago(DateTime(2026, 3, 28, 22, 40), now),
      isNot(contains('yesterday')),
    );
  });

  test('the middle of a speed scale shares the unit of its top, also below '
      'one megabyte per second', () {
    final en = Formats('en', lookupAppLocalizations(const Locale('en')));
    final pl = Formats('pl', lookupAppLocalizations(const Locale('pl')));

    expect(en.speedScale(100000), (top: '100\u00a0kB/s', half: '50'));
    expect(en.speedScale(1000000), (top: '1\u00a0MB/s', half: '0.5'));
    expect(en.speedScale(50000000), (top: '50\u00a0MB/s', half: '25'));
    expect(pl.speedScale(5000000).half, '2,5');
    expect(pl.speedScale(20000000).half, '10');
  });
}
