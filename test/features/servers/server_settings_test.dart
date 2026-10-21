import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/domain/server_settings.dart';
import 'package:peercat/features/servers/daemon_settings_view.dart';
import 'package:peercat/features/servers/server_settings_provider.dart';
import 'package:peercat/features/sessions/client_factory.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

void main() {
  Future<ProviderContainer> open(
    WidgetTester tester,
    String route, {
    List<ServerProfile> profiles = demoProfiles,
    ClientFactory? factory,
  }) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // The transfer list rather than the dashboard, whose sample charts
    // are too wide in the test font.
    final container = await pumpPeercat(
      tester,
      profiles: profiles,
      factory: factory,
      settings: const AppSettings(startScreen: .transfers),
    );
    container.read(routerProvider).go(route);
    await tester.pumpAndSettle();
    return container;
  }

  DaemonOptions daemon(ProviderContainer container, String id) =>
      (container.read(serverSettingsProvider(id)).value! as DaemonSettings)
          .options;

  testWidgets('the daemon parts show their values, and a choice reaches the '
      'daemon at once', (tester) async {
    final container = await open(tester, '/servers/demo-nas/settings');

    expect(find.text('Port 51413 · encryption preferred'), findsOneWidget);
    expect(find.text('On · 412,803 entries'), findsOneWidget);

    await tester.tap(find.text('Network'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Required'));
    await tester.pumpAndSettle();

    expect(daemon(container, 'demo-nas').encryption, Encryption.required);
  });

  testWidgets('the port test tells IPv4 and IPv6 apart and says what to '
      'check when one is closed', (tester) async {
    await open(tester, '/servers/demo-nas/settings/network');

    await tester.tap(find.text('Test port'));
    await tester.pumpAndSettle();

    expect(find.text('IPv4 open'), findsOneWidget);
    expect(find.text('IPv6 closed'), findsOneWidget);
    expect(find.textContaining('port forwarding on the router'), findsOne);
  });

  testWidgets('a day joins the slow mode schedule by its button', (
    tester,
  ) async {
    final container = await open(tester, '/servers/demo-nas/settings/speed');

    await tester.tap(find.text('Sa').first);
    await tester.pumpAndSettle();

    expect(daemon(container, 'demo-nas').slowDays, {1, 2, 3, 4, 5, 6});
    expect(find.textContaining('turns on'), findsOneWidget);
  });

  test('the next start of the slow mode skips the days without it', () {
    // A Wednesday at 08:10, the mode from 01:00; the Sunday between has
    // 25 hours where the clocks go back.
    final now = DateTime(2026, 10, 21, 8, 10);
    const from = Duration(hours: 1);

    expect(
      nextSlowStart(now, from, {1, 2, 3, 4, 5}),
      DateTime(2026, 10, 22, 1),
    );
    expect(nextSlowStart(now, from, {1}), DateTime(2026, 10, 26, 1));
    expect(
      nextSlowStart(now, const Duration(hours: 22), {3}),
      DateTime(2026, 10, 21, 22),
    );
    expect(nextSlowStart(now, from, const {}), isNull);
  });

  testWidgets('an account added through the dialog joins the list, and its '
      'switch reaches JDownloader', (tester) async {
    final container = await open(
      tester,
      '/servers/demo-computer/settings/accounts',
    );

    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), 'storage.example.com');
    await tester.enterText(find.byType(TextField).at(1), 'whiskers');
    await tester.enterText(find.byType(TextField).at(2), 'purr');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(find.text('storage.example.com'), findsOneWidget);
    expect(find.text('The account expired on 10/2/2026'), findsOneWidget);

    await tester.tap(find.byType(Switch).at(1));
    await tester.pumpAndSettle();

    final accounts =
        (container.read(serverSettingsProvider('demo-computer')).value!
                as JDownloaderSettings)
            .accounts;
    expect(accounts.first.enabled, isFalse);
    expect(accounts.last.host, 'storage.example.com');
  });

  testWidgets('a change the server refuses takes back its value and says '
      'why', (tester) async {
    final nas = _SettingsClient();
    await open(
      tester,
      '/servers/nas/settings/downloading',
      profiles: [
        ServerProfile(
          id: 'nas',
          name: 'NAS',
          connection: TransmissionConnection(
            addresses: [Uri.parse('http://nas.example:9091/transmission/rpc')],
          ),
        ),
      ],
      factory: FakeClientFactory({'nas': nas}),
    );
    final start = find.widgetWithText(SwitchListTile, 'Start added torrents');
    expect(tester.widget<SwitchListTile>(start).value, isTrue);

    await tester.tap(start);
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(start).value, isTrue);
    expect(find.textContaining('read-only settings'), findsOneWidget);
    expect(nas.commands.single, isA<SetDaemonOptions>());
  });
}

/// A daemon whose settings cannot be changed.
final class _SettingsClient extends FakeClient implements SettingsSource {
  new()
    : super(
        capabilities: const {Capability.startStop, Capability.serverSettings},
      );

  @override
  Future<ServerSettings> settings() async => const DaemonSettings(
    options: DaemonOptions(
      downloadDir: '/downloads',
      incompleteDirEnabled: false,
      startAddedTorrents: true,
    ),
    version: '4.1.3',
    rpcVersion: '6.0.1',
    jsonRpc: true,
  );

  @override
  Future<void> execute(ClientCommand command) async {
    await super.execute(command);
    if (command is SetDaemonOptions) {
      throw const ServerError('read-only settings');
    }
  }
}
