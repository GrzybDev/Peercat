import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/features/add/add_targets.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

const _hash = '5c0f2e4a9d1b7f3368e2a4c90b1d6e7f8a2c4e61';

final _servers = [
  ServerProfile(
    id: 'nas',
    name: 'NAS',
    connection: TransmissionConnection(
      addresses: [Uri.parse('http://192.168.1.20:9091/transmission/rpc')],
    ),
  ),
  ServerProfile(
    id: 'seedbox',
    name: 'Seedbox',
    connection: TransmissionConnection(
      addresses: [Uri.parse('https://seedbox.example.net/transmission/rpc')],
    ),
    color: .violet,
  ),
];

Map<String, FakeClient> _clients() => {
  'nas': FakeClient()
    ..results.add(
      Snapshot(
        items: [
          for (final (index, folder) in [
            '/data/films',
            '/data/films',
            '/data/linux',
          ].indexed)
            torrent('h$index', state: .seeding, savePath: folder),
        ],
        stats: const ServerStats(freeBytes: 1200000000000),
      ),
    ),
  'seedbox': FakeClient(serverId: 'seedbox'),
};

Future<void> _phone(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(412, 892) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  group('parseText', () {
    test('picks magnet links, bare hashes and torrent addresses out of a '
        'whole message', () {
      final groups = parseText('''
Hi, here they are:
magnet:?xt=urn:btih:$_hash&dn=Alpha
${_hash.toUpperCase()}
<https://cloud.example.net/f/8KQ2/copperwing.part1.rar>
https://files.example.org/d/extras.zip, and
https://torrents.example.org/get/Invented.torrent
not-a-link ftp:/broken mailto:someone@example.org
''');

      expect(groups.whereType<MagnetGroup>().map((g) => g.link.toString()), [
        'magnet:?xt=urn:btih:$_hash&dn=Alpha',
        'magnet:?xt=urn:btih:${_hash.toUpperCase()}',
        'https://torrents.example.org/get/Invented.torrent',
      ]);
      expect(
        groups.first,
        isA<MagnetGroup>().having((g) => g.name, 'name', 'Alpha'),
      );
      expect(groups, hasLength(3), reason: 'other links are no torrents');
    });
  });

  test('offers the folders last used first, then the ones the server uses '
      'most, with how many items each holds', () {
    DownloadItem item(String id, String folder) =>
        torrent(id, savePath: folder);

    expect(
      folderSuggestions(
        ['/data/new', '/data/linux'],
        [
          item('a', '/data/linux'),
          item('b', '/data/films'),
          item('c', '/data/films'),
          item('d', '/data/music'),
        ],
      ),
      [
        ('/data/new', 0),
        ('/data/linux', 1),
        ('/data/films', 2),
        ('/data/music', 1),
      ],
    );
  });

  testWidgets('a pasted magnet link is reviewed and sent to the chosen '
      'server with the folder from the history, and the folder is '
      'remembered', (tester) async {
    await _phone(tester);
    final clients = _clients();
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory(clients),
    );
    container.read(routerProvider).go('/add');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'magnet:?xt=urn:btih:$_hash&dn=Alpha',
    );
    await tester.pumpAndSettle();
    expect(find.text('1 magnet link'), findsOneWidget);

    await tester.tap(find.text('Next: review'));
    await tester.pumpAndSettle();
    expect(find.text('Review and add'), findsOneWidget);
    expect(find.textContaining('TB free'), findsWidgets);

    await tester.tap(find.textContaining('films'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start right away'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    final request = clients['nas']!.added.single as AddMagnet;
    expect(request.magnet.queryParameters['dn'], 'Alpha');
    expect(request.destination, '/data/films');
    expect(request.startPaused, isTrue);
    expect(container.read(folderHistoryProvider)['nas'], ['/data/films']);
    expect(container.read(settingsProvider).startRightAway, isFalse);
    expect(find.text('Review and add'), findsNothing);
  });

  testWidgets('a magnet link no server takes explains which program would '
      'and sends nothing', (tester) async {
    await _phone(tester);
    final container = await pumpPeercat(tester);
    container.read(routerProvider).go('/add');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'magnet:?xt=urn:btih:$_hash',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: review'));
    await tester.pumpAndSettle();

    expect(find.text('No server takes magnet links'), findsOneWidget);
    expect(find.textContaining('Transmission'), findsOneWidget);
    expect(find.text('Add server'), findsOneWidget);
    expect(find.text('Nothing was sent anywhere.'), findsOneWidget);
  });
}
