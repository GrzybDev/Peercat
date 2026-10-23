import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/arrival_glow.dart';
import 'package:peercat/features/transfers/item_row.dart';
import 'package:peercat/features/transfers/transfer_list.dart';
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

  testWidgets('swiping a package waiting for a start right starts it: it '
      'reads as moving until what stays behind shows, and a message tells '
      'what moved and what stayed behind', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final computer = FakeClient(serverId: 'computer', kind: .jdownloader)
      ..results.add(
        Snapshot(
          items: [collectedPackage('c', name: 'Photography course')],
          stats: const ServerStats(),
        ),
      );
    final container = await pumpPeercat(
      tester,
      profiles: [_computer],
      factory: FakeClientFactory({'computer': computer}),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();
    Finder text(String text) => find.textContaining(text, findRichText: true);
    final arrivals = <Set<ItemId>>[];
    container.listen(arrivalsProvider, (_, ids) => arrivals.add(ids));

    await tester.drag(find.text('Photography course'), const Offset(600, 0));
    await tester.pump();
    expect(find.text('Start'), findsOneWidget, reason: 'the swipe names it');
    await tester.pump(const Duration(seconds: 1));

    expect((computer.commands.single as StartItems).ids, [
      const ItemId('computer', 'c'),
    ]);
    expect(text('Moving to downloads…  ·  3 of 4 links'), findsOneWidget);
    expect(
      find.byType(CircularProgressIndicator),
      findsOneWidget,
      reason: 'the glyph spins',
    );
    expect(
      find.text(
        'Moved to downloads: “Photography course”. '
        'The unavailable link stayed in the list.',
      ),
      findsOneWidget,
    );

    final left = collectedPackage(
      'c',
      name: 'Photography course',
      links: const [.offline],
    );
    computer.results.add(
      Snapshot(
        items: [
          torrent('d', serverId: 'computer', name: 'Photography course'),
          left,
        ],
        stats: const ServerStats(),
      ),
    );
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(text('Moving to downloads'), findsNothing);
    expect(text('Not started  ·  1 link  ·  unavailable'), findsOneWidget);
    expect(
      arrivals,
      anyElement(equals({const ItemId('computer', 'd')})),
      reason: 'the download package lights up where it went',
    );

    await tester.drag(find.byType(ItemRow).last, const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(computer.commands, hasLength(1), reason: 'nothing to move');
    expect(find.text('All links are unavailable.'), findsOneWidget);
  });

  for (final reduced in [false, true]) {
    testWidgets('a row whose item comes into the list grows into its place '
        'to the end though the next poll comes meanwhile, '
        '${reduced ? 'at once with reduced motion' : 'and lights up'}', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(412, 892) * 3
        ..devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      if (reduced) {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
      }
      final alpha = torrent('a', name: 'Alpha');
      final charlie = torrent('c', name: 'Charlie');
      final nas = FakeClient()
        ..results.add(
          Snapshot(items: [alpha, charlie], stats: const ServerStats()),
        );
      final container = await pumpPeercat(
        tester,
        profiles: [_servers.first],
        settings: const AppSettings(sort: .name, descending: false),
        factory: FakeClientFactory({'nas': nas}),
      );
      container.read(routerProvider).go('/transfers');
      await tester.pumpAndSettle();
      double slot() =>
          tester.getTopLeft(find.text('Charlie')).dy -
          tester.getTopLeft(find.text('Bravo')).dy;

      nas.results.add(
        Snapshot(
          items: [
            alpha,
            torrent('b', name: 'Bravo'),
            charlie,
          ],
          stats: const ServerStats(),
        ),
      );
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 50));
      await container.read(sessionProvider('nas').notifier).refresh();
      await tester.pump(const Duration(milliseconds: 50));
      if (reduced) {
        expect(slot(), 61);
      } else {
        expect(slot(), inExclusiveRange(0, 61));
        expect(
          find.ancestor(
            of: find.text('Bravo'),
            matching: find.byType(ArrivalGlow),
          ),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(slot(), 61);
      }
    });
  }

  testWidgets('a package on its way to the downloads is not started again, '
      'a start of a package that left the list ends quietly and one the '
      'server finds nothing to move for tells why, neither ending the move '
      'of the first', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final computer = _Refusing()
      ..results.add(
        Snapshot(
          items: [
            collectedPackage('a', name: 'Atlas'),
            collectedPackage('b', name: 'Bestiary'),
          ],
          stats: const ServerStats(),
        ),
      );
    final container = await pumpPeercat(
      tester,
      profiles: [_computer],
      settings: const AppSettings(sort: .name, descending: false),
      factory: FakeClientFactory({'computer': computer}),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();
    Future<void> swipe(String name) async {
      await tester.drag(find.text(name), const Offset(600, 0));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    await swipe('Atlas');
    computer.refusal = const NothingToStart(gone: true);
    await swipe('Atlas');
    expect(computer.commands, hasLength(1), reason: 'it is moving already');

    await swipe('Bestiary');
    expect(computer.commands, hasLength(2));
    expect(
      find.text(
        'Moved to downloads: “Atlas”. '
        'The unavailable link stayed in the list.',
      ),
      findsOneWidget,
      reason: 'no message replaces the last one',
    );

    computer.refusal = const NothingToStart();
    await swipe('Bestiary');
    expect(computer.commands, hasLength(3));
    expect(find.text('All links are unavailable.'), findsOneWidget);
    expect(container.read(startingProvider).keys, [
      const ItemId('computer', 'a'),
    ]);
  });

  for (final desktop in [false, true]) {
    testWidgets('a started package whose every link moves keeps its row as '
        'moving while it is in neither list, and the row goes once a '
        'download package with its links arrives, at once with reduced '
        'motion, ${desktop ? 'in the desktop table' : 'on a phone'}', (
      tester,
    ) async {
      tester.view
        ..physicalSize = desktop
            ? const Size(1440, 900)
            : const Size(412, 892) * 3
        ..devicePixelRatio = desktop ? 1 : 3;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final course = collectedPackage(
        'c',
        name: 'Photography course',
        links: const [.online, .online],
      );
      final computer = FakeClient(serverId: 'computer', kind: .jdownloader)
        ..results.add(Snapshot(items: [course], stats: const ServerStats()));
      final container = await pumpPeercat(
        tester,
        profiles: [_computer],
        settings: AppSettings(transfersView: desktop ? .table : .list),
        factory: FakeClientFactory({'computer': computer}),
      );
      container.read(routerProvider).go('/transfers');
      await tester.pumpAndSettle();
      Finder row(String id) => find.byWidgetPredicate(
        (widget) =>
            widget is ArrivalGlow && widget.id == ItemId('computer', id),
      );

      if (desktop) {
        await tester.tap(find.text('Photography course'));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.f3);
      } else {
        await tester.drag(
          find.text('Photography course'),
          const Offset(600, 0),
        );
      }
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.text('Moved to downloads: “Photography course”.'),
        findsOneWidget,
      );

      computer.results.add(const Snapshot(items: [], stats: ServerStats()));
      await tester.pump(const Duration(seconds: 6));
      expect(
        find.textContaining('Moving to downloads…', findRichText: true),
        findsOneWidget,
        reason: 'the links are in neither list for a moment',
      );

      computer.results.add(
        Snapshot(
          items: [
            DownloadItem(
              id: const ItemId('computer', 'd'),
              name: 'Photography course',
              state: .queued,
              rawState: '',
              extras: PackageExtras(
                links: [
                  for (final link in (course.extras as PackageExtras).links)
                    HosterLink(
                      id: link.id,
                      name: link.name,
                      state: .queued,
                      rawState: '',
                    ),
                ],
              ),
            ),
          ],
          stats: const ServerStats(),
        ),
      );
      for (var wait = 0; wait < 200 && row('d').evaluate().isEmpty; wait++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
        tester
            .getSize(
              find
                  .ancestor(of: row('c'), matching: find.byType(ClipRect))
                  .first,
            )
            .height,
        0,
        reason: 'nothing folds with reduced motion',
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(row('c'), findsNothing);
      expect(container.read(startingProvider), isEmpty);
    });
  }

  testWidgets('pausing a selection with a package waiting for a start pauses '
      'only what downloads, and its undo starts nothing else', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final computer = FakeClient(serverId: 'computer', kind: .jdownloader)
      ..results.add(
        Snapshot(
          items: [
            torrent('d', serverId: 'computer', name: 'Seed archive'),
            collectedPackage('c', name: 'Photography course'),
          ],
          stats: const ServerStats(),
        ),
      );
    final container = await pumpPeercat(
      tester,
      profiles: [_computer],
      factory: FakeClientFactory({'computer': computer}),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Seed archive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photography course'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect((computer.commands.single as StopItems).ids, [
      const ItemId('computer', 'd'),
    ]);
    expect(find.text('Seed archive paused'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((computer.commands.last as StartItems).ids, [
      const ItemId('computer', 'd'),
    ]);
    expect(container.read(startingProvider), isEmpty);
  });

  testWidgets('a start held while JDownloader is away moves nothing yet: '
      'no message, no moving row, and the banner names the start', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final computer = FakeClient(serverId: 'computer', kind: .jdownloader)
      ..results.addAll([
        Snapshot(
          items: [collectedPackage('c', name: 'Kurs fotografii')],
          stats: const ServerStats(),
        ),
        const TimedOut(),
      ]);
    final container = await pumpPeercat(
      tester,
      profiles: [_computer],
      settings: const AppSettings(language: 'pl'),
      factory: FakeClientFactory({'computer': computer}),
    );
    container.read(routerProvider).go('/server/computer');
    await tester.pumpAndSettle();
    computer.connectFailure = const TimedOut();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    await tester.drag(find.text('Kurs fotografii'), const Offset(600, 0));
    await tester.pumpAndSettle();

    expect(
      container.read(sessionProvider('computer')).queued.single,
      isA<StartItems>(),
    );
    expect(computer.commands, isEmpty);
    expect(find.textContaining('Przeniesiono'), findsNothing);
    expect(container.read(startingProvider), isEmpty);
    expect(
      find.text(
        'Uruchomienie „Kurs fotografii” zostanie wysłane po połączeniu',
      ),
      findsOneWidget,
    );
  });

  testWidgets('selected packages waiting for a start start by name, cannot '
      'be forced or paused, and leave the list without a question about '
      'data', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final computer = FakeClient(serverId: 'computer', kind: .jdownloader)
      ..results.add(
        Snapshot(
          items: [
            collectedPackage('a', name: 'Atlas'),
            collectedPackage('b', name: 'Bestiary'),
          ],
          stats: const ServerStats(),
        ),
      );
    final container = await pumpPeercat(
      tester,
      profiles: [_computer],
      factory: FakeClientFactory({'computer': computer}),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Atlas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bestiary'));
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Resume'), findsNothing);

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Download queue items only; 2 not started packages are selected.',
      ),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pause'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing downloads before a start.'), findsOneWidget);
    expect(computer.commands, isEmpty);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('2 items removed from the list.'), findsOneWidget);
    expect(container.read(pendingRemovalsProvider).keys, hasLength(2));
  });

  testWidgets('a package waiting for a start opens into what a start moves, '
      'its links tell whether their files are there and take a priority, '
      'and its page closes with the sheet open on it once the package leaves '
      'the list', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final course = collectedPackage(
      'c',
      name: 'Photography course',
      disabled: const {2},
    );
    final computer =
        FakeClient(
            serverId: 'computer',
            kind: .jdownloader,
            capabilities: const {
              Capability.startStop,
              Capability.remove,
              Capability.links,
            },
          )
          ..results.add(Snapshot(items: [course], stats: const ServerStats()))
          ..itemDetails['c'] = PackageDetails(item: course);
    final container = await pumpPeercat(
      tester,
      profiles: [_computer],
      factory: FakeClientFactory({'computer': computer}),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();
    final links = [
      for (final link in (course.extras as PackageExtras).links) link.id,
    ];

    await tester.tap(find.text('Photography course'));
    await tester.pumpAndSettle();
    expect(find.text('Start moves 3 of 4 links.'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    await tester.pump();
    expect(
      tester.getSemantics(find.text('Start moves 3 of 4 links.')).label,
      'Not started\nStart moves 3 of 4 links.',
      reason: 'the glyph beside the state adds nothing',
    );
    semantics.dispose();
    expect(find.textContaining('Start moves the available'), findsOneWidget);
    expect(find.text('3 available · 1 unavailable'), findsOneWidget);
    expect(find.text('Extraction'), findsNothing);
    final fetched = computer.calls.where((call) => call == 'details').length;
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(
      computer.calls.where((call) => call == 'details'),
      hasLength(fetched),
      reason: 'an unchanged package is not fetched again after a poll',
    );

    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Priority'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Default'));
    await tester.pumpAndSettle();
    final package = computer.commands.single as SetPackagesPriority;
    expect(package.ids, [course.id]);
    expect(
      package.priority,
      HosterPriority.normal,
      reason: 'the package has it, but its links may not',
    );

    await tester.tap(find.textContaining('Links'));
    await tester.pumpAndSettle();
    expect(find.text('Unknown  0'), findsNothing);
    expect(find.textContaining('· Available'), findsNWidgets(3));
    expect(
      find.text('cloud.example.net · Available · disabled'),
      findsOneWidget,
      reason: 'a link switched off still tells whether its file is there',
    );
    await tester.tap(find.text('Unavailable  1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('· Available'), findsNothing);
    expect(find.textContaining('· Unavailable'), findsOneWidget);
    await tester.tap(find.text('All  4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('module-0.zip'));
    await tester.pumpAndSettle();
    expect(find.text('Copy the address'), findsOneWidget);
    expect(find.text('Reset'), findsNothing);
    await tester.tap(find.text('Priority: Default'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Low'));
    await tester.pumpAndSettle();
    final link = computer.commands.last as SetLinksPriority;
    expect(link.links, [links.first]);
    expect(link.priority, HosterPriority.low);

    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InkWell, 'Start').first);
    await tester.pump(const Duration(seconds: 1));
    expect(computer.commands.last, isA<StartItems>());
    expect(
      find.textContaining('Start moves the available'),
      findsOneWidget,
      reason: 'the page stays until the package leaves the list',
    );
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.text('Rename…'), findsOneWidget, reason: 'its sheet is open');

    computer.results.add(const Snapshot(items: [], stats: ServerStats()));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Rename…'), findsNothing);
    expect(find.textContaining('Start moves the available'), findsNothing);
    expect(find.text('Photography course'), findsOneWidget, reason: 'the list');
    expect(
      find.text('Search all servers'),
      findsOneWidget,
      reason: 'only the page of the details closed',
    );
  });

  testWidgets('the priority a sample package not started is given in its '
      'details shows there, and its links take it too', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 892) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await pumpPeercat(
      tester,
      profiles: [demoProfiles.last],
      settings: const AppSettings(startScreen: .transfers),
    );
    await tester.pumpAndSettle();
    // The row shortens the long name in its middle.
    final package = find.textContaining('Photography co');
    await tester.tap(package);
    await tester.pumpAndSettle();
    expect(find.text('Default'), findsOneWidget);

    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Higher'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Higher'), findsOneWidget);

    await tester.tap(find.textContaining('Links'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('photography-module-1.zip'));
    await tester.pumpAndSettle();
    expect(find.text('Priority: Higher'), findsOneWidget);
  });

  testWidgets('on a desktop a start from the details panel, or the package '
      'leaving the list, leaves the panel without a focus, and a package '
      'without available links tells why it cannot start', (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final course = collectedPackage('c', name: 'Photography course');
    final gone = collectedPackage(
      'g',
      name: 'Gone links',
      links: const [.offline, .offline],
    );
    final computer = FakeClient(serverId: 'computer', kind: .jdownloader)
      ..results.add(Snapshot(items: [course, gone], stats: const ServerStats()))
      ..itemDetails['c'] = PackageDetails(item: course)
      ..itemDetails['g'] = PackageDetails(item: gone);
    final container = await pumpPeercat(
      tester,
      profiles: [_computer],
      factory: FakeClientFactory({'computer': computer}),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Gone links').first);
    await tester.pumpAndSettle();
    expect(find.text('All links are unavailable.'), findsOneWidget);
    await tester.tap(find.widgetWithText(InkWell, 'Start').first);
    await tester.pumpAndSettle();
    expect(
      find.text('All links are unavailable.'),
      findsNWidgets(2),
      reason: 'the dimmed start says why',
    );
    expect(computer.commands, isEmpty);

    await tester.tap(find.text('Photography course').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InkWell, 'Start').first);
    await tester.pump(const Duration(seconds: 1));
    expect(computer.commands.single, isA<StartItems>());
    expect(container.read(focusedItemProvider), isNull);

    await tester.tap(find.text('Photography course').first);
    await tester.pump(const Duration(seconds: 1));
    expect(container.read(focusedItemProvider), course.id);
    computer.results.add(Snapshot(items: [gone], stats: const ServerStats()));
    await tester.pump(const Duration(seconds: 6));
    expect(container.read(focusedItemProvider), isNull);
  });

  testWidgets('on a desktop a start held while JDownloader is away keeps the '
      'panel on the package and tells of no move', (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final course = collectedPackage('c', name: 'Photography course');
    final computer = FakeClient(serverId: 'computer', kind: .jdownloader)
      ..results.addAll([
        Snapshot(items: [course], stats: const ServerStats()),
        const TimedOut(),
      ])
      ..itemDetails['c'] = PackageDetails(item: course);
    final container = await pumpPeercat(
      tester,
      profiles: [_computer],
      factory: FakeClientFactory({'computer': computer}),
    );
    container.read(routerProvider).go('/transfers');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Photography course').first);
    await tester.pumpAndSettle();
    computer.connectFailure = const TimedOut();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(InkWell, 'Start').first);
    await tester.pumpAndSettle();
    expect(
      container.read(sessionProvider('computer')).queued.single,
      isA<StartItems>(),
    );
    expect(container.read(focusedItemProvider), course.id);
    expect(find.textContaining('Moved to downloads'), findsNothing);
    expect(container.read(startingProvider), isEmpty);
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

/// A JDownloader that refuses the commands it is given once a refusal is set.
final class _Refusing extends FakeClient {
  new() : super(serverId: 'computer', kind: .jdownloader);

  ClientFailure? refusal;

  @override
  Future<void> execute(ClientCommand command) async {
    await super.execute(command);
    if (refusal case final refusal?) throw refusal;
  }
}
