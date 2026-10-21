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
