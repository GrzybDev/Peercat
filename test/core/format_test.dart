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
}
