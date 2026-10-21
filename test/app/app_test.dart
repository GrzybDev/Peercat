import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/dashboard/server_card.dart';

import '../support/app_harness.dart';

void main() {
  testWidgets('follows the system between the light and dark themes, and '
      'the theme chosen in the settings over it', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = .dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final container = await pumpPeercat(tester);
    PeercatColors colors() =>
        PeercatColors.of(tester.element(find.byType(Scaffold).first));

    expect(colors().bg, PeercatColors.dark.bg);

    tester.platformDispatcher.platformBrightnessTestValue = .light;
    await tester.pumpAndSettle();
    expect(colors().bg, PeercatColors.light.bg);

    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(theme: ThemeChoice.dark, pureBlack: true));
    await tester.pumpAndSettle();
    expect(colors().bg, PeercatColors.pureBlack.bg);
  });

  testWidgets('a first run offers to add a server and opens sample servers '
      'that connect at once', (tester) async {
    await pumpPeercat(tester);
    await tester.pumpAndSettle();

    expect(find.text('Add the first server'), findsOneWidget);
    expect(find.text('Add server'), findsOneWidget);
    expect(find.text('Search the network'), findsOneWidget);

    await tester.ensureVisible(find.text('Try it on sample data'));
    await tester.tap(find.text('Try it on sample data'));
    await tester.pumpAndSettle();

    expect(find.byType(ServerCard), findsNWidgets(3));
    expect(find.text('Connected'), findsNWidgets(3));
  });
}
