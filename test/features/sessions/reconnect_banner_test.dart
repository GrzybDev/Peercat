import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/session.dart';

import '../../support/app_harness.dart';
import 'fake_client.dart';

/// A server whose connect waits while [hold] is pending.
final class _Held extends FakeClient {
  Completer<void>? hold;

  @override
  Future<ServerInfo> connect() async {
    await hold?.future;
    return await super.connect();
  }
}

void main() {
  const lan = 'http://192.168.1.20:9091/transmission/rpc';
  const vpn = 'http://100.101.102.103:9091/transmission/rpc';
  const internet = 'https://seed.example.net/transmission/rpc';
  final nasProfile = ServerProfile(
    id: 'nas',
    name: 'NAS',
    connection: TransmissionConnection(
      addresses: [Uri.parse(lan), Uri.parse(vpn), Uri.parse(internet)],
    ),
  );

  testWidgets('a server away shows each route as it is tried, keeps its '
      'list dimmed with the age of its data and holds commands until it '
      'is back', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final nas = FakeClient()
      ..results.addAll([
        Snapshot(
          items: [torrent('a', name: 'Alpha')],
          stats: const ServerStats(),
        ),
        const TimedOut(),
      ]);
    final factory = FakeClientFactory({'nas': nas});
    final container = await pumpPeercat(
      tester,
      profiles: [nasProfile],
      factory: factory,
      settings: const AppSettings(startScreen: .transfers),
    );
    container.read(routerProvider).go('/server/nas');
    await tester.pumpAndSettle();
    nas.connectFailure = const TimedOut();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    final listener = factory.routeListeners['nas']!;
    listener(lan, RouteState.failed);
    listener(vpn, RouteState.failed);
    listener(internet, RouteState.trying);
    await container
        .read(sessionProvider('nas').notifier)
        .execute(StopItems([const ItemId('nas', 'a')]));
    await tester.pumpAndSettle();

    expect(find.text('Reconnecting to NAS… attempt 3 of 3'), findsOneWidget);
    expect(
      find.text('LAN and VPN do not answer; now through Internet'),
      findsOneWidget,
    );
    expect(find.textContaining(RegExp(r'data \d+ s old')), findsOneWidget);
    expect(
      find.text('Stopping “Alpha” waits until the server is back'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(find.textContaining('waits until the server'), findsNothing);
    expect(container.read(sessionProvider('nas')).queued, isEmpty);
  });

  testWidgets('while the server is away, the age of its data and the wait '
      'for the next try move on', (tester) async {
    final nas = FakeClient()
      ..results.addAll([
        Snapshot(
          items: [torrent('a', name: 'Alpha')],
          stats: const ServerStats(),
        ),
        const RateLimited(retryAfter: Duration(seconds: 30)),
      ]);
    final container = await pumpPeercat(
      tester,
      profiles: [nasProfile],
      factory: FakeClientFactory({'nas': nas}),
      settings: const AppSettings(startScreen: .transfers),
      overrides: [
        clockProvider.overrideWithValue(() => tester.binding.clock.now()),
      ],
    );
    container.read(routerProvider).go('/server/nas');
    await tester.pumpAndSettle();
    nas.connectFailure = const TimedOut();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    int seconds(RegExp pattern) => int.parse(
      pattern
          .firstMatch(tester.widget<Text>(find.textContaining(pattern)).data!)!
          .group(1)!,
    );
    final age = RegExp(r'data (\d+) s old');
    final wait = RegExp(r'next try in (\d+)\ss');
    final (ageBefore, waitBefore) = (seconds(age), seconds(wait));

    await tester.pump(const Duration(seconds: 10));

    expect(seconds(age), ageBefore + 10);
    expect(seconds(wait), waitBefore - 10);

    await tester.pump(const Duration(minutes: 10));

    expect(find.textContaining('data 10 min old'), findsOneWidget);
  });

  testWidgets('Try now keeps the banner and its chain of routes while the '
      'attempt runs', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final nas = _Held()
      ..results.addAll([
        Snapshot(
          items: [torrent('a', name: 'Alpha')],
          stats: const ServerStats(),
        ),
        const TimedOut(),
      ]);
    final factory = FakeClientFactory({'nas': nas});
    final container = await pumpPeercat(
      tester,
      profiles: [nasProfile],
      factory: factory,
      settings: const AppSettings(startScreen: .transfers),
    );
    container.read(routerProvider).go('/server/nas');
    await tester.pumpAndSettle();
    nas.connectFailure = const TimedOut();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('NAS does not answer'), findsOneWidget);

    nas.hold = Completer();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Try now'));
    await tester.pump();
    factory.routeListeners['nas']!(lan, RouteState.trying);
    await tester.pumpAndSettle();

    expect(find.text('Reconnecting to NAS… attempt 1 of 3'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Try now'), findsOneWidget);
  });
}
