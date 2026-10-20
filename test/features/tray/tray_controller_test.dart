import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi/nativeapi.dart' show Rectangle;
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/tray/tray_controller.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/desktop/tray_menu.dart';
import 'package:peercat/platform/desktop/tray_service.dart';
import 'package:peercat/platform/desktop/window_service.dart';

import '../sessions/fake_client.dart';

ServerProfile _profile(String id, String name) => ServerProfile(
  id: id,
  name: name,
  connection: TransmissionConnection(
    addresses: [Uri.parse('http://$id.example:9091/transmission/rpc')],
  ),
);

class _Profiles extends ProfilesNotifier {
  new(this._profiles);

  final List<ServerProfile> _profiles;

  @override
  List<ServerProfile> build() => _profiles;
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(language: 'en');

  @override
  void update(AppSettings Function(AppSettings settings) change) =>
      state = change(state);
}

class _FakeTray extends Fake implements TrayService {
  List<TrayEntry> Function()? entries;
  VoidCallback? click;
  final tooltips = <String>[];
  final icons = <Uint8List>[];

  @override
  void start({
    required Uint8List icon,
    required String tooltip,
    required List<TrayEntry> Function() entries,
    required VoidCallback onClick,
    required VoidCallback onDoubleClick,
  }) {
    this.entries = entries;
    click = onClick;
    icons.add(icon);
    tooltips.add(tooltip);
  }

  @override
  void setTooltip(String tooltip) => tooltips.add(tooltip);

  @override
  void setIcon(Uint8List png) => icons.add(png);

  @override
  void menuChanged() {}

  bool visible = true;

  @override
  void setVisible({required bool visible}) => this.visible = visible;

  @override
  ({Rectangle icon, Rectangle workArea})? place() => (
    icon: const Rectangle(x: 1700, y: 1040, width: 24, height: 32),
    workArea: const Rectangle(x: 0, y: 0, width: 1920, height: 1032),
  );
}

class _FakeWindow extends Fake implements WindowService {
  int shown = 0;
  final calls = <String>[];

  @override
  final ValueNotifier<bool> visible = ValueNotifier(true);

  @override
  final ValueNotifier<WindowMode> mode = ValueNotifier(.full);

  @override
  bool justHidCompact = false;

  @override
  Future<void> showCompact({
    required Rectangle anchor,
    required Rectangle workArea,
  }) async {
    calls.add('compact');
    mode.value = .compact;
    visible.value = true;
  }

  @override
  void hideToTray() {
    calls.add('hide');
    mode.value = .full;
    visible.value = false;
  }

  @override
  Future<void> show() async {
    shown++;
    calls.add('full');
    mode.value = .full;
    visible.value = true;
  }
}

const Set<Capability> _transmission = {
  Capability.startStop,
  Capability.globalStartStop,
  Capability.globalSpeedLimits,
  Capability.alternativeSpeed,
};

void main() {
  late FakeClient nas;
  late FakeClient seedbox;
  late _FakeTray tray;
  late _FakeWindow window;
  late ProviderContainer container;
  late TrayController controller;
  late List<(int, bool)> drawn;

  Future<void> start(List<ServerProfile> profiles) async {
    container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(() => _Profiles(profiles)),
        settingsProvider.overrideWith(_Settings.new),
        appVisibilityProvider.overrideWithValue(ValueNotifier(false)),
        clientFactoryProvider.overrideWithValue(
          FakeClientFactory({'nas': nas, 'seedbox': seedbox}),
        ),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    controller = TrayController(
      container,
      tray: tray,
      window: window,
      darkTaskbar: ValueNotifier(true),
      quit: () {},
      draw: ({required attention, required dark}) async {
        drawn.add((attention, dark));
        return Uint8List(0);
      },
    );
    await controller.start();
    await pumpEventQueue();
  }

  List<String> labels(List<TrayEntry> entries) => [
    for (final entry in entries)
      switch (entry) {
        TrayItem(:final label, :final check) =>
          check == .none ? label : '$label [${check.name}]',
        TraySubmenu(:final label) => '$label >',
        TraySeparator() => '---',
      },
  ];

  TrayEntry find(List<TrayEntry> entries, String label) => entries.firstWhere(
    (entry) => switch (entry) {
      TrayItem(label: final text) ||
      TraySubmenu(label: final text) => text == label,
      TraySeparator() => false,
    },
  );

  setUp(() {
    tray = _FakeTray();
    window = _FakeWindow();
    drawn = [];
    nas = FakeClient(capabilities: _transmission)
      ..results.add(
        Snapshot(
          items: [
            torrent('a', downloadRate: 1200000),
            torrent('b', state: .error, errorText: 'No space left on device'),
          ],
          stats: const ServerStats(
            downloadRate: 1200000,
            uploadRate: 300000,
            normalDownloadLimit: 5000000,
            alternativeSpeed: true,
          ),
        ),
      );
    seedbox = FakeClient(serverId: 'seedbox', capabilities: _transmission)
      ..results.add(
        Snapshot(
          items: [torrent('c', serverId: 'seedbox', uploadRate: 2000000)],
          stats: const ServerStats(
            uploadRate: 2000000,
            normalDownloadLimit: 5000000,
            normalUploadLimit: 1000000,
            alternativeSpeed: false,
          ),
        ),
      );
  });

  test('tells speeds, activity, attention and connections on hover', () async {
    await start([_profile('nas', 'NAS'), _profile('seedbox', 'Seedbox')]);

    expect(
      controller.tooltip(),
      'Peercat\n'
      '↓ 1.2 MB/s · ↑ 2.3 MB/s\n'
      '2 active · 1 needs attention\n'
      '2 of 2 servers connected',
    );
    expect(tray.tooltips.last, controller.tooltip());
    expect(drawn.last, (1, true), reason: 'the badge counts the disk error');
  });

  test('says so when no server is added', () async {
    await start(const []);

    expect(controller.tooltip(), 'Peercat\nNo server has been added yet.');
    expect(labels(controller.menu()), [
      'Open Peercat',
      'Add from the clipboard',
      'Add a file…',
      '---',
      'Settings',
      'Quit Peercat',
    ]);
  });

  test('offers the controls of all servers and of each one', () async {
    await start([_profile('nas', 'NAS'), _profile('seedbox', 'Seedbox')]);
    final menu = tray.entries!();

    expect(labels(menu), [
      'Open Peercat',
      'Add from the clipboard',
      'Add a file…',
      '---',
      'Needs attention (1) >',
      '---',
      'Resume all',
      'Pause all',
      'Download limit >',
      'Upload limit >',
      'Slow mode (1 of 2) [mixed]',
      'Servers >',
      '---',
      'Settings',
      'Quit Peercat',
    ]);
    final attention = find(menu, 'Needs attention (1)') as TraySubmenu;
    expect(labels(attention.entries), [
      'No space in the download folder · NAS',
    ]);
    final download = find(menu, 'Download limit') as TraySubmenu;
    expect(labels(download.entries), [
      'No limit',
      '1 MB/s',
      '2 MB/s',
      '5 MB/s [checked]',
      '10 MB/s',
      '20 MB/s',
      '50 MB/s',
      '---',
      'Custom…',
    ], reason: 'both servers share the 5 MB/s limit');
    final upload = find(menu, 'Upload limit') as TraySubmenu;
    expect(
      labels(upload.entries).where((label) => label.contains('[')),
      isEmpty,
      reason: 'the servers differ',
    );
    final servers = find(menu, 'Servers') as TraySubmenu;
    expect(labels(servers.entries), ['NAS >', 'Seedbox >']);
    expect(labels((servers.entries.first as TraySubmenu).entries), [
      'Resume all',
      'Pause all',
      'Download limit >',
      'Upload limit >',
      'Slow mode [checked]',
    ]);
  });

  test('carries out the chosen control on the servers it names', () async {
    await start([_profile('nas', 'NAS'), _profile('seedbox', 'Seedbox')]);
    final menu = tray.entries!();

    (find(menu, 'Pause all') as TrayItem).onSelected();
    final download = find(menu, 'Download limit') as TraySubmenu;
    (find(download.entries, '10 MB/s') as TrayItem).onSelected();
    (find(menu, 'Slow mode (1 of 2)') as TrayItem).onSelected();
    final servers = find(menu, 'Servers') as TraySubmenu;
    final seedboxMenu = find(servers.entries, 'Seedbox') as TraySubmenu;
    (find(seedboxMenu.entries, 'Resume all') as TrayItem).onSelected();
    await pumpEventQueue();

    String describe(ClientCommand command) => switch (command) {
      ControlDownloads(:final control) => control.name,
      SetGlobalSpeedLimits(
        :final downloadBytesPerSecond,
        :final uploadBytesPerSecond,
      ) =>
        'limit $downloadBytesPerSecond/$uploadBytesPerSecond',
      SetAlternativeSpeed(:final enabled) => 'slow $enabled',
      _ => '$command',
    };
    expect(nas.commands.map(describe), [
      'stop',
      'limit 10000000/null',
      'slow true',
    ]);
    expect(seedbox.commands.map(describe), [
      'stop',
      'limit 10000000/1000000',
      'slow true',
      'start',
    ], reason: 'the upload limit stays; slow mode goes on for all');
  });

  test('redraws the icon only when the badge or the taskbar changes', () async {
    await start([_profile('nas', 'NAS')]);
    final before = drawn.length;

    nas.results.add(
      Snapshot(
        items: [torrent('a', downloadRate: 900000)],
        stats: const ServerStats(downloadRate: 900000),
      ),
    );
    container.read(sessionProvider('nas').notifier).retryNow();
    await pumpEventQueue();

    expect(drawn.sublist(before), [(0, true)]);
    expect(tray.tooltips.last, contains('↓ 900 kB/s'));
  });

  test('leaves the speeds out of the tooltip and the icon out of the tray '
      'with the window open, when the settings say so', () async {
    await start([_profile('nas', 'NAS')]);
    expect(tray.visible, isTrue);

    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(tooltipSpeeds: false, trayAlways: false));
    await pumpEventQueue();

    expect(tray.tooltips.last, isNot(contains('MB/s')));
    expect(tray.visible, isFalse, reason: 'the window is open');

    window.visible.value = false;
    expect(tray.visible, isTrue, reason: 'the icon stands in for the window');
  });

  test('a click opens the compact window from the tray, closes it, and '
      'brings an open full window to the front', () async {
    await start([_profile('nas', 'NAS')]);
    window.visible.value = false;

    tray.click!();
    tray.click!();
    await pumpEventQueue();
    window.justHidCompact = true;
    tray.click!();
    await pumpEventQueue();
    window.justHidCompact = false;
    await window.show();
    tray.click!();
    await pumpEventQueue();

    expect(window.calls, [
      'compact',
      'hide',
      'full',
      'full',
    ], reason: 'the click that took the focus from it closes it only once');
  });
}
