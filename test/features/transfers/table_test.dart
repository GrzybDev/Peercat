import 'dart:io';

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kDoubleTapTimeout, kSecondaryButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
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

FakeClient _client() =>
    FakeClient(
        capabilities: const {
          Capability.startStop,
          Capability.remove,
          Capability.queueMove,
          Capability.itemSpeedLimits,
        },
      )
      ..results.add(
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

Future<(FakeClient, ProviderContainer)> _open(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(1440, 900)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = _client();
  final container = await pumpPeercat(
    tester,
    profiles: [_nas],
    settings: const AppSettings(
      startScreen: .transfers,
      transfersView: .table,
      sort: .name,
      descending: false,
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

  testWidgets('the menu copies magnet links, sets the priority and opens the '
      'properties', (tester) async {
    final (client, container) = await _open(tester);
    client.itemDetails['a'] = TorrentDetails(
      item: torrent('a', name: 'Alpha'),
      files: const [],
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
      magnetLink: 'magnet:?xt=urn:btih:a&dn=Alpha',
    );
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

    await tester.tap(find.text('Alpha').first, buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Copy magnet link'));
    await tester.pumpAndSettle();
    expect(copied, 'magnet:?xt=urn:btih:a&dn=Alpha');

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
