import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/speed_history.dart';
import 'package:peercat/features/stats/limits_sheet.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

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

  testWidgets('the limits sheet sets a quick download limit and keeps the '
      'upload limit, the slow mode switch turns it on, and a custom limit is '
      'saved', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final nas =
        FakeClient(
            capabilities: const {
              Capability.globalSpeedLimits,
              Capability.alternativeSpeed,
            },
          )
          ..results.add(
            const Snapshot(
              items: [],
              stats: ServerStats(
                uploadLimit: 5000000,
                normalUploadLimit: 5000000,
                alternativeSpeed: false,
              ),
            ),
          );
    final container = await pumpPeercat(
      tester,
      profiles: [
        ServerProfile(
          id: 'nas',
          name: 'NAS',
          connection: TransmissionConnection(
            addresses: [Uri.parse('http://192.168.1.20:9091/transmission/rpc')],
          ),
        ),
      ],
      factory: FakeClientFactory({'nas': nas}),
    );
    container.read(routerProvider).go('/stats');
    await tester.pumpAndSettle();

    unawaited(showLimitsSheet(tester.element(find.byType(Scaffold).last)));
    await tester.pumpAndSettle();
    expect(find.text('Speed limits'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, '10'));
    await tester.pumpAndSettle();
    final limits = nas.commands.whereType<SetGlobalSpeedLimits>().single;
    expect(limits.downloadBytesPerSecond, 10000000);
    expect(limits.uploadBytesPerSecond, 5000000);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(
      nas.commands.whereType<SetAlternativeSpeed>().single.enabled,
      isTrue,
    );

    // The field still builds while the dialog fades out after saving.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Custom…').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '2,5');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(
      nas.commands
          .whereType<SetGlobalSpeedLimits>()
          .last
          .downloadBytesPerSecond,
      2500000,
    );
  });
}
