import 'dart:io';

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kDoubleTapTimeout, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/details/details_page.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/transfers/transfer_table.dart';
import 'package:peercat/features/transfers/transfers_model.dart';
import 'package:peercat/platform/desktop/file_opener.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

final _nas = ServerProfile(
  id: 'nas',
  name: 'NAS',
  connection: TransmissionConnection(
    addresses: [Uri.parse('http://192.168.1.20:9091/transmission/rpc')],
  ),
);

Future<(_Torrents, ProviderContainer)> _open(
  WidgetTester tester, {
  Size size = const Size(1440, 900),
  bool detailsBelow = true,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = _Torrents();
  final container = await pumpPeercat(
    tester,
    profiles: [_nas],
    settings: AppSettings(
      startScreen: .transfers,
      transfersView: .table,
      sort: .name,
      descending: false,
      detailsBelow: detailsBelow,
    ),
    factory: FakeClientFactory({'nas': client}),
  );
  await tester.pumpAndSettle();
  return (client, container);
}

List<String> _names(WidgetTester tester) {
  double top(String name) => tester.getTopLeft(find.text(name).first).dy;
  return ['Alpha', 'Bravo', 'Charlie', 'Delta']
    ..sort((a, b) => top(a).compareTo(top(b)));
}

void main() {
  testWidgets('a column header sorts the table and a second click turns the '
      'order round', (tester) async {
    await _open(tester);
    expect(_names(tester), ['Alpha', 'Bravo', 'Charlie', 'Delta']);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_names(tester), ['Bravo', 'Delta', 'Charlie', 'Alpha']);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_names(tester), ['Alpha', 'Charlie', 'Delta', 'Bravo']);
  });

  testWidgets('Ctrl and Shift widen the selection, and F4 pauses every '
      'chosen item at once', (tester) async {
    final (client, _) = await _open(tester);

    await tester.tap(find.text('Alpha').first);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(find.text('Charlie'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Bravo'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pumpAndSettle();

    final pause = client.commands.whereType<StopItems>().single;
    expect(pause.ids.toSet(), {
      const ItemId('nas', 'a'),
      const ItemId('nas', 'c'),
    });
  });

  testWidgets('Delete removes the focused item from the list with undo, and '
      'the columns can be chosen', (tester) async {
    final (_, container) = await _open(tester);

    await tester.tap(find.text('Delta'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(container.read(pendingRemovalsProvider).keys, {
      const ItemId('nas', 'd'),
    });

    await tester.tap(find.text('Columns'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxMenuButton, 'Added'));
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).tableColumns,
      contains(TableColumn.added),
    );
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('a mapped item opens from the menu, by Enter or a double '
      'click, and shows in its folder', (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final files = _Files();
    final client = FakeClient(capabilities: const {Capability.startStop})
      ..results.add(
        Snapshot(
          items: [
            torrent('a', name: 'Alpha', progress: 1, savePath: '/mnt/data/iso'),
            torrent('b', name: 'Bravo', savePath: '/srv/elsewhere'),
          ],
          stats: const ServerStats(),
        ),
      );
    await pumpPeercat(
      tester,
      profiles: [
        _nas.copyWith(
          pathMappings: const [
            PathMapping(remote: '/mnt/data', local: '/media/nas'),
          ],
        ),
      ],
      settings: const AppSettings(
        startScreen: .transfers,
        transfersView: .table,
        sort: .name,
        descending: false,
      ),
      factory: FakeClientFactory({'nas': client}),
      overrides: [fileOpenerProvider.overrideWithValue(files)],
    );
    await tester.pumpAndSettle();
    final separator = Platform.pathSeparator;
    final alpha = '/media/nas${separator}iso${separator}Alpha';

    await tester.tap(find.text('Alpha').first);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Alpha').first);
    await tester.pumpAndSettle();
    expect(files.calls, ['open $alpha']);

    await tester.tap(find.text('Alpha').first);
    await tester.pump(kDoubleTapTimeout);
    await tester.tap(find.text('Alpha').first);
    await tester.pumpAndSettle();
    expect(files.calls, ['open $alpha'], reason: 'slower clicks only select');

    await tester.pump(const Duration(seconds: 1));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(files.calls.last, 'open $alpha');

    await tester.tap(find.text('Alpha').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open folder'));
    await tester.pumpAndSettle();
    expect(files.calls.last, 'reveal $alpha');

    await tester.tap(find.text('Bravo').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<MenuItemButton>(
            find.widgetWithText(MenuItemButton, 'Open folder'),
          )
          .onPressed,
      isNull,
      reason: 'no mapping covers /srv',
    );
  });

  testWidgets('the menu and toolbar of packages waiting for a start offer '
      'Start and grey what needs a download or files with the reason; F3 '
      'starts them, and their row reads as moving until the download '
      'package arrives, then folds away', (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final atlas = collectedPackage('a', name: 'Atlas', links: const [.online]);
    final computer =
        FakeClient(
            serverId: 'computer',
            kind: .jdownloader,
            capabilities: const {
              Capability.startStop,
              Capability.forceStart,
              Capability.remove,
              Capability.removeWithData,
              Capability.queueMove,
            },
          )
          ..results.add(
            Snapshot(
              items: [
                atlas,
                collectedPackage('b', name: 'Bestiary'),
                collectedPackage('g', name: 'Gone', links: const [.offline]),
              ],
              stats: const ServerStats(),
            ),
          );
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
      settings: const AppSettings(
        startScreen: .transfers,
        transfersView: .table,
        sort: .name,
        descending: false,
      ),
      factory: FakeClientFactory({'computer': computer}),
    );
    await tester.pumpAndSettle();
    VoidCallback? pressed(String label) => tester
        .widget<MenuItemButton>(find.widgetWithText(MenuItemButton, label))
        .onPressed;

    await tester.tap(find.text('Atlas').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Atlas').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();

    expect(pressed('Start'), isNotNull);
    for (final label in [
      'Force start',
      'Pause',
      'Remove with data…',
      'Open',
      'Open folder',
    ]) {
      expect(pressed(label), isNull, reason: label);
    }
    expect(
      find.byTooltip(
        'Download queue items only; 1 not started package is selected.',
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('Nothing is on disk before a start.'), findsWidgets);
    expect(find.byTooltip('Nothing downloads before a start.'), findsOneWidget);
    expect(pressed('Remove from the list'), isNotNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip(
                'Pause (F4)\nNothing downloads before a start.',
              ),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pump(const Duration(milliseconds: 500));
    expect((computer.commands.single as StartItems).ids, [
      const ItemId('computer', 'a'),
    ]);
    expect(find.text('Moving to downloads…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    computer.results.add(
      Snapshot(
        items: [
          collectedPackage('b', name: 'Bestiary'),
          collectedPackage('g', name: 'Gone', links: const [.offline]),
          DownloadItem(
            id: const ItemId('computer', 'd'),
            name: 'Atlas',
            state: .queued,
            rawState: '',
            extras: PackageExtras(
              links: [
                for (final link in (atlas.extras as PackageExtras).links)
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
    for (var wait = 0; wait < 200; wait++) {
      if (container.read(sessionProvider('computer')).items.containsKey('d')) {
        break;
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 120));
    expect(
      tester
          .getSize(
            find
                .ancestor(
                  of: find.text('Moving to downloads…'),
                  matching: find.byType(ClipRect),
                )
                .first,
          )
          .height,
      inExclusiveRange(0, Sizes.tableRow),
      reason: 'it folds away',
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Moving to downloads…'), findsNothing);

    // The context menu stays open behind its keys until a click elsewhere.
    await tester.tapAt(const Offset(1200, 860));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Gone'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyEvent(LogicalKeyboardKey.f3);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('All links are unavailable.'),
      ),
      findsOneWidget,
    );
    expect(computer.commands, hasLength(1));
  });

  testWidgets('a column grows by its edge and moves by its title, and both '
      'are kept', (tester) async {
    final (_, container) = await _open(tester);
    final size = find.text('Size');
    final before = tester.getSize(
      find.ancestor(of: size, matching: find.byType(SizedBox)).first,
    );

    // The edge sits at the right end of the column.
    await tester.dragFrom(
      tester.getTopRight(find.byType(DragTarget<TableColumn>).at(1)) +
          const Offset(4, 15),
      const Offset(40, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).tableWidths[TableColumn.size],
      closeTo(84 + 40, 3),
    );

    final drag = await tester.startGesture(tester.getCenter(size));
    await drag.moveBy(const Offset(-20, 0));
    await drag.moveTo(tester.getCenter(find.text('Server')));
    await drag.up();
    await tester.pumpAndSettle();

    expect(container.read(settingsProvider).tableColumns.take(3), [
      TableColumn.name,
      TableColumn.size,
      TableColumn.server,
    ]);
    expect(before.height, 30);
  });

  testWidgets('a column dragged rightwards lands after the one it is dropped '
      'on, the last place too, and a column shown from the menu keeps the '
      'order', (tester) async {
    final (_, container) = await _open(tester, size: const Size(1920, 1080));
    List<TableColumn> columns() =>
        container.read(settingsProvider).tableColumns;
    Future<void> move(String title, String onto, {required bool right}) async {
      final drag = await tester.startGesture(
        tester.getCenter(find.text(title)),
      );
      await drag.moveBy(Offset(right ? 20 : -20, 0));
      await drag.moveTo(tester.getCenter(find.text(onto)));
      await drag.up();
      await tester.pumpAndSettle();
    }

    await move('Server', 'Size', right: true);
    expect(columns().take(3), [
      TableColumn.name,
      TableColumn.size,
      TableColumn.server,
    ]);
    await move('Server', 'Ratio', right: true);
    expect(columns().last, TableColumn.server);
    await move('State', 'Size', right: false);

    await tester.tap(find.text('Columns'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxMenuButton, 'Queue'));
    await tester.pumpAndSettle();
    expect(columns(), [
      TableColumn.name,
      TableColumn.state,
      TableColumn.size,
      TableColumn.progress,
      TableColumn.seeds,
      TableColumn.peers,
      TableColumn.downloadSpeed,
      TableColumn.uploadSpeed,
      TableColumn.eta,
      TableColumn.ratio,
      TableColumn.server,
      TableColumn.queue,
    ]);
  });

  testWidgets('the name column saves no width from the space it fills, and '
      'keeps one it is widened to', (tester) async {
    final (_, container) = await _open(tester, size: const Size(1920, 1080));
    double name() => tester
        .getSize(
          find
              .ancestor(of: find.text('Name'), matching: find.byType(Expanded))
              .at(1),
        )
        .width;
    // The name's edge sits just before the next column's title.
    Offset edge() =>
        tester.getTopLeft(find.byType(DragTarget<TableColumn>).first) +
        const Offset(-4, 15);
    final filled = name();
    expect(filled, greaterThan(400));

    await tester.dragFrom(
      edge(),
      const Offset(-40, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(name(), filled);
    expect(container.read(settingsProvider).tableWidths[TableColumn.name], 280);

    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    expect(name(), 280);

    await tester.dragFrom(
      edge(),
      const Offset(40, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(
      container.read(settingsProvider).tableWidths[TableColumn.name],
      closeTo(280 + 40, 3),
    );
  });

  testWidgets('details beside the table leave it the whole width until an '
      'item is focused, and go below it where the table would be too '
      'narrow, with their sections stacked', (tester) async {
    final (_, container) = await _open(tester, detailsBelow: false);
    final table = find.byType(TransferTable);
    final details = find.byType(DetailsPage);
    final full = tester.getSize(table).width;
    expect(details, findsNothing);

    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(tester.getSize(details).width, 420);
    expect(tester.getSize(table).width, full - 421);
    expect(tester.getTopLeft(details).dx, tester.getTopRight(table).dx + 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.pumpAndSettle();
    expect(details, findsNothing);
    expect(tester.getSize(table).width, full);

    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    tester.view.physicalSize = const Size(1024, 720);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(details).dy,
      greaterThan(tester.getBottomLeft(table).dy),
    );
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byIcon(Symbols.vertical_split_rounded),
              matching: find.byType(IconButton),
            ),
          )
          .onPressed,
      isNull,
      reason: 'the details do not fit beside the table',
    );
    expect(
      tester.getTopLeft(find.text('SWARM AND TRACKER')).dy,
      greaterThan(tester.getBottomLeft(find.text('TRANSFER')).dy),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(details).dx, tester.getTopRight(table).dx + 1);
    expect(container.read(settingsProvider).detailsBelow, isFalse);
  });

  testWidgets('with reduced motion the details and the filters beside the '
      'table open and close at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _open(tester, detailsBelow: false);
    final details = find.byType(DetailsPage);

    final filters = find.byType(FilterSidebar);

    await tester.tap(find.text('Alpha'));
    await tester.pump();
    expect(tester.getSize(details).width, 420);

    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pump();
    expect(details, findsNothing);
    expect(filters, findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pump();
    expect(tester.getSize(filters).width, 232);
  });

  testWidgets('the glyph of a package not started names its state only '
      'while the table hides its state column', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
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
      profiles: [
        ServerProfile(
          id: 'computer',
          name: 'Computer',
          connection: JDownloaderLocalConnection(
            address: Uri.parse('http://192.168.1.30:3128'),
          ),
        ),
      ],
      settings: const AppSettings(
        startScreen: .transfers,
        transfersView: .table,
      ),
      factory: FakeClientFactory({'computer': computer}),
    );
    await tester.pumpAndSettle();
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
      reason: 'the state column names it',
    );

    container
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            tableColumns: [
              for (final column in s.tableColumns)
                if (column != .state) column,
            ],
          ),
        );
    await tester.pumpAndSettle();
    expect(rowLabel(), startsWith('Not started\nPhotography course'));
    semantics.dispose();
  });

  testWidgets('in the smallest desktop window a server page fits its toolbar '
      'with the columns button as an icon, and the details below give way '
      'to the table', (tester) async {
    final (_, container) = await _open(tester, size: const Size(800, 600));
    container.read(routerProvider).go('/server/nas');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Columns'), findsOneWidget);
    expect(tester.getSize(find.byType(DetailsPage)).height, 160);
    expect(
      tester.getSize(find.byType(TransferTable)).height,
      greaterThan(31 + Sizes.tableRow),
    );

    tester.view.physicalSize = const Size(1024, 720);
    await tester.pumpAndSettle();
    expect(find.text('Columns'), findsOneWidget);
    expect(tester.getSize(find.byType(DetailsPage)).height, greaterThan(160));
    expect(
      tester.getSize(find.byType(TransferTable)).height,
      31 + 3 * Sizes.tableRow,
    );
  });

  testWidgets('the sections of the details below a wide table stand side by '
      'side', (tester) async {
    await _open(tester, size: const Size(1920, 1080));

    await tester.tap(find.text('Alpha'));
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('SWARM AND TRACKER')).dy,
      tester.getTopLeft(find.text('TRANSFER')).dy,
    );
  });

  testWidgets('a package waiting for a start shows its facts in three '
      'sections under a wide table, and the menu sets the priority of the '
      'package with its links', (tester) async {
    tester.view
      ..physicalSize = const Size(1920, 1080)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final course = collectedPackage('c', name: 'Photography course');
    final computer =
        FakeClient(
            serverId: 'computer',
            kind: .jdownloader,
            capabilities: const {Capability.startStop, Capability.links},
          )
          ..results.add(Snapshot(items: [course], stats: const ServerStats()))
          ..itemDetails['c'] = PackageDetails(item: course);
    await pumpPeercat(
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
      settings: const AppSettings(
        startScreen: .transfers,
        transfersView: .table,
      ),
      factory: FakeClientFactory({'computer': computer}),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Photography course').first);
    await tester.pumpAndSettle();
    expect(
      {
        for (final title in ['PACKAGE', 'LINKS', 'LOCATION'])
          tester.getTopLeft(find.text(title)).dy,
      },
      hasLength(1),
      reason: 'side by side',
    );

    await tester.tap(
      find.text('Photography course').first,
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SubmenuButton, 'Priority'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Highest'));
    await tester.pumpAndSettle();
    final priority = computer.commands.single as SetPackagesPriority;
    expect(priority.ids, [course.id]);
    expect(priority.priority, HosterPriority.highest);
  });

  testWidgets('the menu copies the magnet links of the chosen torrents in one '
      'request, sets the priority and opens the properties', (tester) async {
    final (client, container) = await _open(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(tableDetails: false));

    await tester.tap(find.text('Charlie').first);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Alpha').first);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alpha').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy magnet link'));
    await tester.pumpAndSettle();
    expect(copied, 'magnet:?xt=urn:btih:c\nmagnet:?xt=urn:btih:a');
    expect(client.linkRequests, [
      [const ItemId('nas', 'c'), const ItemId('nas', 'a')],
    ]);
    expect(client.calls, isNot(contains('details')));
    expect(find.text('2 magnet links copied'), findsOneWidget);

    client.linkFailure = const TimedOut();
    await tester.tap(find.text('Alpha').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy magnet link'));
    await tester.pumpAndSettle();
    expect(find.text('The server did not answer in time'), findsOneWidget);

    await tester.pump(kDoubleTapTimeout);
    await tester.tap(find.text('Alpha').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Alpha').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Priority'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('High'));
    await tester.pumpAndSettle();
    final options = client.commands.whereType<SetTorrentOptions>().single;
    expect(options.priority, TorrentPriority.high);
    expect(options.ids, [const ItemId('nas', 'a')]);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).tableDetails, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).tableFilters, isFalse);
  });
}

/// A Transmission server with four torrents, whose magnet links the test
/// decides.
final class _Torrents extends FakeClient implements MagnetLinkSource {
  new()
    : super(
        capabilities: const {
          Capability.startStop,
          Capability.remove,
          Capability.queueMove,
          Capability.itemSpeedLimits,
          Capability.globalStartStop,
          Capability.alternativeSpeed,
        },
      ) {
    results.add(
      Snapshot(
        items: [
          torrent('a', name: 'Alpha', progress: 0.2),
          torrent('b', name: 'Bravo', progress: 0.9),
          torrent('c', name: 'Charlie'),
          torrent('d', name: 'Delta', progress: 0.7),
        ],
        stats: const ServerStats(),
      ),
    );
  }

  /// The torrents of each request for magnet links so far.
  final linkRequests = <List<ItemId>>[];

  /// What a request for magnet links throws, if anything.
  ClientFailure? linkFailure;

  @override
  Future<Map<ItemId, String>> magnetLinks(List<ItemId> ids) async {
    linkRequests.add(ids);
    if (linkFailure case final failure?) throw failure;
    return {for (final id in ids) id: 'magnet:?xt=urn:btih:${id.nativeId}'};
  }
}

class _Files extends Fake implements FileOpener {
  final calls = <String>[];

  @override
  Future<bool> open(String path) async {
    calls.add('open $path');
    return true;
  }

  @override
  Future<bool> reveal(String path) async {
    calls.add('reveal $path');
    return true;
  }
}
