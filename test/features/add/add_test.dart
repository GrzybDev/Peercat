import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/features/add/add_page.dart';
import 'package:peercat/features/add/add_targets.dart';
import 'package:peercat/features/details/details_page.dart';
import 'package:peercat/features/intake/intake_provider.dart';
import 'package:peercat/features/sessions/session.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

const _hash = '5c0f2e4a9d1b7f3368e2a4c90b1d6e7f8a2c4e61';

// An invented two-file torrent, bencoded by hand.
final _torrentBytes = Uint8List.fromList(
  utf8.encode(
    [
      'd8:announce25:http://a.example/announce',
      '4:infod5:filesld6:lengthi3000e4:pathl9:movie.mkveed',
      '6:lengthi500e4:pathl10:extras.mkveee4:name8:Invented',
      '12:piece lengthi16384e6:pieces20:${'B' * 20}e',
      'e',
    ].join(),
  ),
);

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

// The NAS already has the torrent, with one tracker.
FakeClient _alreadyOnNas(Map<String, FakeClient> clients) => clients['nas']!
  ..addResult = const AddResult(id: ItemId('nas', _hash), duplicate: true)
  ..itemDetails[_hash] = TorrentDetails(
    item: torrent(_hash, name: 'Alpha'),
    files: const [],
    trackers: const [
      TorrentTracker(
        id: 0,
        tier: 0,
        announce: 'https://tracker.example.net/announce',
        host: 'tracker.example.net',
      ),
    ],
    peers: const [],
    options: const TorrentOptions(
      downloadLimited: false,
      downloadLimit: 0,
      uploadLimited: false,
      uploadLimit: 0,
      ratioMode: .global,
      ratioLimit: 2,
      idleMode: .global,
      idleLimit: Duration(minutes: 30),
      peerLimit: 50,
      priority: .normal,
      honorsSessionLimits: true,
      queuePosition: 0,
    ),
  );

Future<void> _phone(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(412, 892) * 3
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  group('parseText', () {
    test('splits a whole message into magnet links, bare hashes, torrent '
        'addresses and one package of every other link', () {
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
      final links = groups.whereType<LinksGroup>().single;
      expect(links.hosts, ['cloud.example.net', 'files.example.org']);
      expect(groups.last, links, reason: 'the package comes last');
    });

    test('takes the links of a .txt list and skips files it cannot add', () {
      final groups = parseFiles([
        PickedFile(
          name: 'links.TXT',
          bytes: Uint8List.fromList(
            utf8.encode('https://a.example/1\r\nhttps://b.example/2\r\n'),
          ),
        ),
        PickedFile(name: 'Invented.torrent', bytes: _torrentBytes),
        PickedFile(name: 'broken.torrent', bytes: Uint8List.fromList([1, 2])),
        PickedFile(name: 'podcasts.nzb', bytes: Uint8List(4)),
        PickedFile(name: 'photo.jpg', bytes: Uint8List(4)),
      ]);

      expect(groups, hasLength(3));
      expect((groups[0] as LinksGroup).links, hasLength(2));
      expect((groups[1] as TorrentGroup).torrent.name, 'Invented');
      expect(groups[2], isA<ContainerGroup>());
      expect(groups[2].kind, IntakeKind.nzb);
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

  testWidgets('a torrent goes with the priority, peer limit and queue place '
      'chosen in the review', (tester) async {
    await _phone(tester);
    final clients = _clients();
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory(clients),
    );
    container
        .read(routerProvider)
        .go('/add', extra: 'magnet:?xt=urn:btih:$_hash&dn=Alpha');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: review'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('High'));
    await tester.tap(find.text('High'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Advanced'));
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('First in the queue'));
    expect(find.text('default from NAS'), findsOneWidget);
    await tester.tap(find.byIcon(Symbols.add_rounded).last);
    await tester.tap(find.text('First in the queue'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    final request = clients['nas']!.added.single as AddMagnet;
    expect(request.priority, TorrentPriority.high);
    expect(request.peerLimit, 5);
    expect(request.queueFirst, isTrue);
  });

  testWidgets('the free space follows the folder typed in the review once '
      'typing pauses', (tester) async {
    await _phone(tester);
    final clients = _clients()..['nas'] = _Spacious();
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory(clients),
    );
    container
        .read(routerProvider)
        .go('/add', extra: 'magnet:?xt=urn:btih:$_hash&dn=Alpha');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: review'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, "The server's default folder"),
      '/data/big',
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('5.0 TB free'), findsNothing);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(find.text('5.0 TB free'), findsOneWidget);
    expect((clients['nas']! as _Spacious).asked, ['/data/big']);
  });

  testWidgets('the free space follows the server picked in the review, asked '
      'of its own last folder', (tester) async {
    await _phone(tester);
    final nas = _Spacious();
    final seedbox = _Spacious(serverId: 'seedbox');
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory({'nas': nas, 'seedbox': seedbox}),
    );
    container.read(folderHistoryProvider.notifier)
      ..remember('nas', '/data/films')
      ..remember('seedbox', '/srv/torrents');
    container
        .read(routerProvider)
        .go('/add', extra: 'magnet:?xt=urn:btih:$_hash&dn=Alpha');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: review'));
    await tester.pumpAndSettle();
    expect(nas.asked, ['/data/films']);

    await tester.tap(find.text('Seedbox'));
    await tester.pumpAndSettle();

    expect(find.text('/srv/torrents'), findsOneWidget);
    expect(seedbox.asked, ['/srv/torrents']);
  });

  testWidgets('a torrent the server already has offers only the trackers it '
      'lacks, and adds them to the existing torrent', (tester) async {
    await _phone(tester);
    final clients = _clients();
    final nas = _alreadyOnNas(clients);
    final container = await pumpPeercat(
      tester,
      profiles: [_servers.first],
      factory: FakeClientFactory(clients),
    );
    container.read(routerProvider).go('/add');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'magnet:?xt=urn:btih:$_hash'
      '&tr=https%3A%2F%2Ftracker.example.net%2Fannounce'
      '&tr=udp%3A%2F%2Ftracker.example.org%3A1337%2Fannounce',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: review'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(find.text('This torrent is already on NAS'), findsOneWidget);
    expect(
      find.text('udp://tracker.example.org:1337/announce'),
      findsOneWidget,
    );
    await tester.tap(find.text('Add the trackers'));
    await tester.pumpAndSettle();

    final command = nas.commands.whereType<AddTrackers>().single;
    expect(command.id, const ItemId('nas', _hash));
    expect(command.announceUrls, ['udp://tracker.example.org:1337/announce']);
  });

  testWidgets('a torrent the server already has with all its trackers is '
      'just shown: its details open and the review is gone', (tester) async {
    await _phone(tester);
    final clients = _clients();
    _alreadyOnNas(clients);
    final container = await pumpPeercat(
      tester,
      profiles: [_servers.first],
      factory: FakeClientFactory(clients),
    );
    container.read(routerProvider).go('/add');
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextField),
      'magnet:?xt=urn:btih:$_hash',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: review'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Just show'));
    await tester.pumpAndSettle();

    final details = find.byType(DetailsPage);
    expect(details, findsOneWidget);
    expect(find.byType(AddPage, skipOffstage: false), findsNothing);
    Navigator.of(tester.element(details)).pop();
    await tester.pumpAndSettle();
    expect(find.byType(DetailsPage), findsNothing);
    expect(container.read(routerProvider).state.uri.path, '/');
  });

  testWidgets('a file no server takes explains which program would and sends '
      'nothing', (tester) async {
    await _phone(tester);
    final clients = _clients();
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory(clients),
    );
    container.read(intakeProvider.notifier).addAll([
      const ContainerFile('missing.nzb', .nzb),
    ]);
    await tester.pumpAndSettle();
    expect(
      find.text('Review and add'),
      findsNothing,
      reason: 'a file that cannot be read has nothing to add',
    );

    container.read(routerProvider).go('/add');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'https://a.example/1');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: review'));
    await tester.pumpAndSettle();

    expect(find.text('No server takes file-host links'), findsOneWidget);
    expect(find.textContaining('JDownloader 2'), findsOneWidget);
    expect(find.text('Add server'), findsOneWidget);
    expect(clients['nas']!.added, isEmpty);
  });

  testWidgets('a magnet link from the system asks for the server when two '
      'take it, and can keep the choice for the next ones', (tester) async {
    await _phone(tester);
    final clients = _clients();
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory(clients),
    );
    await tester.pumpAndSettle();

    container.read(intakeProvider.notifier).addAll([
      MagnetLink(Uri.parse('magnet:?xt=urn:btih:$_hash&dn=Alpha')),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('SEND TO SERVER'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Seedbox'),
      ),
    );
    await tester.tap(find.text('Always send magnet links here'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next: review'));
    await tester.pumpAndSettle();

    expect(find.text('Review and add'), findsOneWidget);
    expect(find.textContaining('Seedbox (Transmission)'), findsOneWidget);
    expect(container.read(settingsProvider).defaultServers, {
      IntakeKind.magnet: 'seedbox',
    });
    expect(container.read(intakeProvider), isEmpty);

    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(clients['seedbox']!.added.single, isA<AddMagnet>());
  });

  testWidgets('text another app shares opens what it holds, such as a '
      'magnet link in a message', (tester) async {
    await _phone(tester);
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory(_clients()),
    );
    await tester.pumpAndSettle();

    container.read(intakeProvider.notifier).addAll([
      const SharedText(
        'Look at this one: magnet:?xt=urn:btih:$_hash&dn=Alpha ok?',
      ),
    ]);
    await tester.pumpAndSettle();

    expect(find.text('SEND TO SERVER'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
  });

  testWidgets('a torrent file is reviewed with its files, and the unticked '
      'ones and a new name reach the server', (tester) async {
    await _phone(tester);
    final clients = _clients();
    final nas = clients['nas']!
      ..addResult = const AddResult(id: ItemId('nas', 'new'));
    final container = await pumpPeercat(
      tester,
      profiles: [_servers.first],
      factory: FakeClientFactory(clients),
    );
    final groups = parseFiles([
      PickedFile(name: 'Invented.torrent', bytes: _torrentBytes),
    ]);
    unawaited(
      container
          .read(routerProvider)
          .push('/add', extra: AddIntake(groups: groups)),
    );
    await tester.pumpAndSettle();

    expect(find.text('FILES · 2 OF 2'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Invented'),
      'Invented (2026)',
    );
    await tester.ensureVisible(find.text('extras.mkv'));
    await tester.tap(find.text('extras.mkv'));
    await tester.pumpAndSettle();
    expect(find.text('FILES · 1 OF 2'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    final request = nas.added.single as AddTorrentFile;
    expect(request.metainfo, _torrentBytes);
    expect(request.unwantedFiles, {1});
    final rename = nas.commands.whereType<RenameItem>().single;
    expect(rename.id, const ItemId('nas', 'new'));
    expect(rename.name, 'Invented (2026)');
    expect(newTrackers(groups.single, const []), ['http://a.example/announce']);
  });

  testWidgets('a link container goes to JDownloader with the chosen folder '
      'and the choice to start it', (tester) async {
    await _phone(tester);
    final computer = FakeClient(
      serverId: 'computer',
      kind: .jdownloader,
      capabilities: const {Capability.addLinks, Capability.addContainers},
    )..results.add(const Snapshot(items: [], stats: ServerStats()));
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
      factory: FakeClientFactory({'computer': computer}),
    );
    final metalink = Uint8List.fromList(utf8.encode('<metalink/>'));
    unawaited(
      container
          .read(routerProvider)
          .push(
            '/add',
            extra: AddIntake(
              groups: parseFiles([
                PickedFile(name: 'Holiday.meta4', bytes: metalink),
              ]),
            ),
          ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '/output/Holiday');
    await tester.pumpAndSettle();
    expect(find.text('Start right away'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    final request = computer.added.single as AddContainer;
    expect(request.content, metalink);
    expect(request.type, ContainerType.meta4);
    expect(request.destination, '/output/Holiday');
    expect(request.startPaused, isFalse);
  });

  group('a links group for JDownloader', () {
    Future<_Checking> open(WidgetTester tester, [_Checking? checking]) async {
      tester.view
        ..physicalSize = const Size(1300, 1000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final computer = checking ?? _Checking();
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
        factory: FakeClientFactory({'computer': computer}),
        settings: const AppSettings(startScreen: .transfers),
        overrides: [
          clockProvider.overrideWithValue(() => tester.binding.clock.now()),
        ],
      );
      unawaited(
        container
            .read(routerProvider)
            .push(
              '/add',
              extra: AddIntake(
                groups: parseText(
                  [
                    'https://cloud.example.net/f/1/copperwing.part1.rar',
                    'https://cloud.example.net/f/2/copperwing.part2.rar',
                    'https://files.example.org/d/extras.zip',
                  ].join('\n'),
                ),
              ),
            ),
      );
      // The bar of a running check moves until it ends, so no settling yet.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      return computer;
    }

    testWidgets('is checked first: unavailable links start unticked, '
        'packages take new names and the add keeps what the review chose', (
      tester,
    ) async {
      final computer = await open(tester);

      expect(computer.checks, [hasLength(3)]);
      expect(find.text('Checking'), findsNWidgets(3));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('Checked 3 of 3'), findsOneWidget);
      expect(find.text('2 available · 1 unavailable'), findsOneWidget);
      expect(find.text('cloud.example.net · 1.6\u00a0GB'), findsOneWidget);
      expect(find.text('files.example.org · file removed'), findsOneWidget);
      expect(find.text('Add 2 links to download'), findsOneWidget);

      await tester.tap(find.byTooltip('Rename package').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Copperwing footage');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Copperwing footage'), findsOneWidget);

      await tester.tap(find.text('Remove unavailable'));
      await tester.pumpAndSettle();
      expect(find.text('extras.zip'), findsNothing);
      expect(find.text('Remove unavailable'), findsNothing);

      await tester.tap(find.text('copperwing.part2.rar'));
      await tester.pumpAndSettle();
      expect(find.text('Add 1 link to download'), findsOneWidget);
      await tester.ensureVisible(find.text('Start right away'));
      await tester.tap(find.text('Start right away'));
      await tester.pumpAndSettle();
      expect(find.text('Add 1 link to download'), findsNothing);
      await tester.tap(find.text('Add 1 link'));
      await tester.pumpAndSettle();
      expect(find.text('Added without starting: 1 link'), findsOneWidget);

      final added = computer.added.single as AddLinks;
      expect(added.startPaused, isTrue);
      final checked = added.checked!;
      expect(checked.check, 'check-1');
      expect(checked.skipped, {
        const ItemId('computer', 'link-1'),
        const ItemId('computer', 'link-2'),
      });
      expect(checked.packageNames, {
        const ItemId('computer', 'package-0'): 'Copperwing footage',
      });
      expect(computer.dropped, isEmpty, reason: 'the add took the check');
    });

    testWidgets('closed without adding, the review drops the check', (
      tester,
    ) async {
      final computer = await open(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      expect(computer.added, isEmpty);
      expect(computer.dropped, ['check-1']);
    });

    testWidgets('counts the links it was given until the check finds the '
        'first one', (tester) async {
      await open(tester, _Checking(silent: 1));

      expect(find.text('LINKS · 3 OF 3'), findsOneWidget);
      expect(find.text('Checked 0 of 3'), findsOneWidget);
      expect(find.text('Add 3 links to download'), findsOneWidget);
    });

    testWidgets('gives way to the plain add when the check has found nothing '
        'in its time, as for a link that waits for a captcha', (tester) async {
      final computer = await open(tester, _Checking(silent: null));
      for (var second = 0; second < 30; second++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pumpAndSettle();

      expect(computer.dropped, ['check-1']);
      expect(find.text('copperwing.part1.rar'), findsOneWidget);
      expect(find.text('Package name'), findsOneWidget);
      await tester.tap(find.text('Add 3 links to download'));
      await tester.pumpAndSettle();

      final added = computer.added.single as AddLinks;
      expect(added.checked, isNull);
      expect(added.links, hasLength(3));
    });

    testWidgets('keeps its check and the choices made through a blip in the '
        'connection', (tester) async {
      final computer = await open(tester);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('copperwing.part2.rar'));
      await tester.pumpAndSettle();

      computer.results.add(const Unreachable('relay hiccup'));
      await tester.pump(const Duration(seconds: 5));
      expect(computer.calls, contains('close'), reason: 'the poll failed');
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();

      expect(computer.checks, hasLength(1));
      expect(computer.dropped, isEmpty);
      expect(find.text('Checked 3 of 3'), findsOneWidget);
      expect(find.text('Add 1 link to download'), findsOneWidget);
    });
  });
}

/// A JDownloader that checks links: the first answer that finds them is
/// still checking.
final class _Checking extends FakeClient implements LinkCheckSource {
  /// Creates the server.
  ///
  /// [silent] how many answers find nothing yet; null for a check that
  /// never finds anything.
  new({this.silent = 0})
    : super(
        serverId: 'computer',
        kind: .jdownloader,
        capabilities: const {Capability.addLinks, Capability.addContainers},
      ) {
    results.add(const Snapshot(items: [], stats: ServerStats()));
  }

  final int? silent;
  final checks = <List<Uri>>[];
  final dropped = <String>[];
  var _answers = 0;

  @override
  Future<String> checkLinks(List<Uri> links) async {
    checks.add(links);
    return 'check-${checks.length}';
  }

  @override
  Future<LinkGrabberSnapshot> checked(String check) async {
    final answer = _answers++;
    final silent = this.silent;
    if (silent == null || answer < silent) {
      return const LinkGrabberSnapshot(packages: [], collecting: true);
    }
    final done = answer > silent;
    HosterLink link(
      int index,
      String name,
      String host,
      int size, {
      LinkAvailability availability = .online,
    }) => HosterLink(
      id: ItemId(serverId, 'link-$index'),
      name: name,
      state: .stopped,
      rawState: '',
      host: host,
      sizeBytes: size,
      availability: done ? availability : .unknown,
    );
    return LinkGrabberSnapshot(
      packages: [
        LinkGrabberPackage(
          id: ItemId(serverId, 'package-0'),
          name: 'copperwing',
          links: [
            link(0, 'copperwing.part1.rar', 'cloud.example.net', 1600000000),
            link(1, 'copperwing.part2.rar', 'cloud.example.net', 1500000000),
          ],
          sizeBytes: 3100000000,
        ),
        LinkGrabberPackage(
          id: ItemId(serverId, 'package-1'),
          name: 'extras',
          links: [
            link(
              2,
              'extras.zip',
              'files.example.org',
              0,
              availability: .offline,
            ),
          ],
        ),
      ],
      collecting: !done,
    );
  }

  @override
  Future<void> dropCheck(String check) async => dropped.add(check);
}

/// A server that tells the free space of any folder.
final class _Spacious extends FakeClient implements FreeSpaceSource {
  new({super.serverId});

  final asked = <String>[];

  @override
  Future<int?> freeSpaceAt(String path) async {
    asked.add(path);
    return 5000000000000;
  }
}
