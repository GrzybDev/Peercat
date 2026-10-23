import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/item_row.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/platform/app_visibility.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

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
    color: ServerColor.violet,
  ),
];

final _computer = ServerProfile(
  id: 'computer',
  name: 'Computer',
  connection: JDownloaderLocalConnection(
    address: Uri.parse('http://192.168.1.30:3128'),
  ),
);

/// Two servers with invented torrents, answering every poll alike.
Map<String, FakeClient> _clients() => {
  'nas': FakeClient()
    ..results.add(
      Snapshot(
        items: [
          torrent('a', name: 'Źródła danych 2026', labels: {'linux'}),
          torrent('b', name: 'Copperwing', state: .seeding, labels: {'films'}),
        ],
        stats: const ServerStats(),
      ),
    ),
  'seedbox': FakeClient(serverId: 'seedbox')
    ..results.add(
      Snapshot(
        items: [
          torrent('c', serverId: 'seedbox', name: 'Moonlit Alley'),
          torrent(
            'd',
            serverId: 'seedbox',
            name: 'Kittenix',
            state: .error,
            labels: {'linux-iso'},
          ),
        ],
        stats: const ServerStats(),
      ),
    ),
};

class _Profiles extends ProfilesNotifier {
  @override
  List<ServerProfile> build() => _servers;
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(sort: .name, descending: false);
}

ProviderContainer _container(FakeAsync async, Map<String, FakeClient> clients) {
  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWith(_Profiles.new),
      settingsProvider.overrideWith(_Settings.new),
      appVisibilityProvider.overrideWithValue(ValueNotifier(true)),
      clientFactoryProvider.overrideWithValue(FakeClientFactory(clients)),
      clockProvider.overrideWithValue(
        () => DateTime.utc(2026, 10, 20).add(async.elapsed),
      ),
    ],
    retry: (_, _) => null,
  );
  addTearDown(container.dispose);
  container
    ..listen(allSessionsProvider, (_, _) {})
    ..listen(pendingRemovalsProvider, (_, _) {});
  async.flushMicrotasks();
  return container;
}

void main() {
  test('values of one filter group widen the list, groups narrow it, labels '
      'match exactly and the search ignores case and Polish letters', () {
    fakeAsync((async) {
      final container = _container(async, _clients());
      final filter = container.read(transferFilterProvider.notifier);
      List<String> shown() => [
        for (final id in container.read(listingProvider(null)).ids) id.nativeId,
      ];

      expect(shown(), ['b', 'd', 'c', 'a']);

      filter
        ..toggleState(.downloading)
        ..toggleState(.errors);
      expect(shown(), ['d', 'c', 'a']);

      filter.toggleServer('nas');
      expect(shown(), ['a']);

      filter
        ..clear()
        ..toggleLabel('linux');
      expect(shown(), ['a'], reason: 'linux-iso is another label');

      filter
        ..toggleLabel('linux')
        ..toggleLabel('');
      expect(shown(), ['c']);

      filter
        ..clear()
        ..search('ZRODLA');
      expect(shown(), ['a']);
    });
  });

  testWidgets('the seconds before a removal from the list count down while '
      'the item stays the same', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory(_clients()),
      overrides: [
        clockProvider.overrideWithValue(() => tester.binding.clock.now()),
      ],
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();

    container.read(pendingRemovalsProvider.notifier).remove([
      const ItemId('nas', 'b'),
    ]);
    await tester.pump();
    expect(find.textContaining('in 5 s'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('in 3 s'), findsOneWidget);
  });

  test('removing from the list waits five seconds for undo, then sends one '
      'call per server and keeps the rows until the servers confirm', () {
    fakeAsync((async) {
      final clients = _clients();
      final container = _container(async, clients);
      final removals = container.read(pendingRemovalsProvider.notifier);
      const a = ItemId('nas', 'a');
      const c = ItemId('seedbox', 'c');

      removals.remove([a]);
      async.elapse(const Duration(seconds: 4));
      removals.undo([a]);
      async.elapse(const Duration(seconds: 10));
      expect(clients['nas']!.commands, isEmpty);

      removals.remove([a, c]);
      async.elapse(const Duration(seconds: 5));
      final nas = clients['nas']!.commands.single as RemoveItems;
      final seedbox = clients['seedbox']!.commands.single as RemoveItems;
      expect(nas.ids, [a]);
      expect(nas.deleteData, isFalse);
      expect(seedbox.ids, [c]);
      expect(container.read(pendingRemovalsProvider).keys, {a, c});

      clients['nas']!.results.add(
        Snapshot(
          items: [torrent('b', name: 'Copperwing', state: .seeding)],
          stats: const ServerStats(),
        ),
      );
      async.elapse(const Duration(seconds: 5));
      expect(container.read(pendingRemovalsProvider).keys, {c});
    });
  });

  testWidgets('holding a row starts the selection, and pausing the selected '
      'items asks each server once, with undo', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final clients = _clients();
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      settings: const AppSettings(sort: .name, descending: false),
      factory: FakeClientFactory(clients),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(ItemRow).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ItemRow).at(3));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect((clients['seedbox']!.commands.single as StopItems).ids, [
      const ItemId('seedbox', 'c'),
    ]);
    expect((clients['nas']!.commands.single as StopItems).ids, [
      const ItemId('nas', 'a'),
    ]);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(clients['nas']!.commands.last, isA<StartItems>());
    expect(clients['seedbox']!.commands.last, isA<StartItems>());
  });

  testWidgets('an empty result tells what the filters hide and speaks of the '
      'search only while there is one', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory(_clients()),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();
    final filter = container.read(transferFilterProvider.notifier)
      ..toggleState(.verifying);
    await tester.pumpAndSettle();

    expect(find.text('No items for these filters'), findsOneWidget);
    expect(find.text('The filters hide 4 items.'), findsOneWidget);
    expect(find.textContaining('the search'), findsNothing);

    filter.search('copper');
    await tester.pumpAndSettle();
    expect(
      find.text('1 item matches the search, but the filters hide it.'),
      findsOneWidget,
    );
    expect(find.text('Clear filters, keep the search'), findsOneWidget);

    filter.search('');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear filters'));
    await tester.pumpAndSettle();
    expect(find.byType(ItemRow), findsNWidgets(4));
  });

  testWidgets('while JDownloader checks the links of a package waiting for a '
      'start, its row tells their count and the check, and the unavailable '
      'ones only once the check ends', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final computer = FakeClient(serverId: 'computer', kind: .jdownloader)
      ..results.addAll([
        Snapshot(
          items: [
            collectedPackage(
              'c',
              links: [.online, .offline, .unknown, .unknown],
              checking: true,
            ),
          ],
          stats: const ServerStats(),
        ),
        Snapshot(items: [collectedPackage('c')], stats: const ServerStats()),
      ]);
    await pumpPeercat(
      tester,
      profiles: [_computer],
      settings: const AppSettings(startScreen: .transfers),
      factory: FakeClientFactory({'computer': computer}),
    );
    // The check's spinner never lets the frames settle.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    Finder line(String text) => find.textContaining(text, findRichText: true);

    expect(line('Not started  ·  4 links  ·  '), findsOneWidget);
    expect(line('checking links'), findsOneWidget);
    expect(line('unavailable'), findsNothing);

    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(
      line('Not started  ·  4 links  ·  1 unavailable  ·  3.2'),
      findsOneWidget,
    );
    expect(line('checking links'), findsNothing);
  });

  testWidgets('a package waiting in the link grabber reads as not started '
      'after the queued items, with its unavailable links before what a '
      'short row cuts, and its filter shows only while one waits', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final computer = FakeClient(serverId: 'computer', kind: .jdownloader);
    final clients = {
      'nas': FakeClient()
        ..results.add(
          Snapshot(
            items: [
              torrent('q', name: 'Queued', state: .queued),
              torrent('s', name: 'Stopped', state: .stopped),
              torrent('d', name: 'Downloading'),
            ],
            stats: const ServerStats(),
          ),
        ),
      'computer': computer
        ..results.add(
          Snapshot(
            items: [collectedPackage('c', name: 'Photography course')],
            stats: const ServerStats(),
          ),
        ),
    };
    final container = await pumpPeercat(
      tester,
      profiles: [_servers.first, _computer],
      factory: FakeClientFactory(clients),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();
    List<String> rows() => [
      for (final row in tester.widgetList<ItemRow>(find.byType(ItemRow)))
        row.id.nativeId,
    ];
    Finder chip(String label) =>
        find.widgetWithText(FilterChip, label, skipOffstage: false);

    expect(rows(), ['d', 'q', 'c', 's']);
    expect(
      find.textContaining(
        'Not started  ·  4 links  ·  1 unavailable  ·  3.2',
        findRichText: true,
      ),
      findsOneWidget,
    );
    String rowLabel() => tester
        .getSemantics(
          find.ancestor(
            of: find.text('Photography course'),
            matching: find.byType(InkWell),
          ),
        )
        .label;
    expect(
      RegExp('Not started').allMatches(rowLabel()),
      hasLength(1),
      reason: 'the row says its state once',
    );
    Future<void> showAs(Density density) async {
      final router = container.read(routerProvider)..go('/');
      await tester.pumpAndSettle();
      container
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(density: density));
      router.go('/transfers');
      await tester.pumpAndSettle();
    }

    await showAs(.compact);
    expect(
      rowLabel(),
      startsWith('Not started\nPhotography course'),
      reason: 'the glyph names the state, which a compact row shows alone',
    );
    await showAs(.standard);
    semantics.dispose();

    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(chip('Not started  1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show 1 result'));
    await tester.pumpAndSettle();
    expect(rows(), ['c']);

    computer.results.add(const Snapshot(items: [], stats: ServerStats()));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('The filters hide 3 items.'), findsOneWidget);
    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    expect(chip('Not started  0'), findsOneWidget, reason: 'it is still on');

    await tester.tap(chip('Not started  0'));
    await tester.pumpAndSettle();
    expect(chip('Not started  0'), findsNothing);
    expect(chip('Queued  1'), findsOneWidget);
  });

  testWidgets("Shift on a desktop server's own list selects the range of its "
      'rows alone', (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      settings: const AppSettings(sort: .name, descending: false),
      factory: FakeClientFactory(_clients()),
    );
    container.read(routerProvider).go('/server/nas');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Copperwing'));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('Źródła danych 2026'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();

    expect(container.read(selectionProvider), {
      const ItemId('nas', 'b'),
      const ItemId('nas', 'a'),
    }, reason: "the other server's items sort between them on the full list");
  });

  testWidgets('a torrent opens into its details, and unticking a file there '
      'tells the server not to download it', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final clients = _clients();
    final item = torrent('a', name: 'Źródła danych 2026');
    clients['nas']!.itemDetails['a'] = TorrentDetails(
      item: item,
      files: const [
        TorrentFileEntry(
          index: 0,
          path: 'Źródła/movie.mkv',
          sizeBytes: 900000000,
          doneBytes: 450000000,
          wanted: true,
          priority: .normal,
        ),
        TorrentFileEntry(
          index: 1,
          path: 'Źródła/extras.mkv',
          sizeBytes: 100000000,
          doneBytes: 0,
          wanted: true,
          priority: .normal,
        ),
      ],
      trackers: const [],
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
    final container = await pumpPeercat(
      tester,
      profiles: _servers,
      factory: FakeClientFactory(clients),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Źródła danych 2026'));
    await tester.pumpAndSettle();
    expect(find.text('Overview'), findsOneWidget);

    await tester.tap(find.textContaining('Files'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();

    final wanted = clients['nas']!.commands.single as SetFilesWanted;
    expect(wanted.files, [1]);
    expect(wanted.wanted, isFalse);

    // The field still builds while the dialog fades out after saving.
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move data…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '/data/archive');
    await tester.tap(find.widgetWithText(FilledButton, 'Move'));
    await tester.pumpAndSettle();
    expect(
      clients['nas']!.commands.whereType<SetLocation>().single.path,
      '/data/archive',
    );
  });
}
