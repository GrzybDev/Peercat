import 'dart:io';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout, kSecondaryButton;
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
