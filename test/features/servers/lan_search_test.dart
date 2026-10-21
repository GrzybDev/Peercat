import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/clients/lan_search.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/servers/lan_search_page.dart';

import '../../support/app_harness.dart';

/// A network with a Transmission that asks for a password and a
/// JDownloader that is already added.
final class _Network extends LanSearch {
  final searched = <List<String>>[];

  @override
  Future<Map<String, List<String>>> networks() async => {
    '192.168.1.0/24': ['192.168.1.20', '192.168.1.30'],
  };

  @override
  Stream<FoundServer> search(
    List<String> hosts, {
    void Function(int done)? onProgress,
  }) async* {
    searched.add(hosts);
    onProgress?.call(1);
    yield FoundServer(
      kind: .transmission,
      address: Uri.parse('http://192.168.1.20:9091/transmission/rpc'),
      needsPassword: true,
    );
    onProgress?.call(2);
    yield FoundServer(
      kind: .jdownloader,
      address: Uri.parse('http://192.168.1.30:3128'),
    );
  }
}

void main() {
  testWidgets('the network search lists what it finds, marks servers '
      'already added and opens the wizard with the address of the one '
      'chosen', (tester) async {
    final network = _Network();
    final container = await pumpPeercat(
      tester,
      profiles: [
        ServerProfile(
          id: 'computer',
          name: 'Computer',
          connection: JDownloaderLocalConnection(
            address: Uri.parse('http://192.168.1.30:3128'),
          ),
        ),
      ],
      settings: const AppSettings(startScreen: .transfers),
      overrides: [lanSearchProvider.overrideWithValue(network)],
    );
    unawaited(container.read(routerProvider).push('/servers/search'));
    await tester.pumpAndSettle();

    expect(network.searched, [
      ['192.168.1.20', '192.168.1.30'],
    ]);
    expect(find.text('2 servers found'), findsOneWidget);
    expect(find.textContaining('192.168.1.0/24'), findsOneWidget);
    expect(
      find.text('192.168.1.20:9091 · asks for a password'),
      findsOneWidget,
    );
    expect(
      find.text('192.168.1.30:3128 · local API · added as Computer'),
      findsOneWidget,
    );

    await tester.tap(find.text('Transmission'));
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(
        TextField,
        'http://192.168.1.20:9091/transmission/rpc',
      ),
      findsOneWidget,
    );
  });
}
