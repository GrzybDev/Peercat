import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/app/widgets/number_stepper.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/domain/server_settings.dart';
import 'package:peercat/features/servers/daemon_settings_view.dart';
import 'package:peercat/features/servers/server_settings_provider.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/features/sessions/session.dart';

import '../../support/app_harness.dart';
import '../sessions/fake_client.dart';

void main() {
  Future<ProviderContainer> open(
    WidgetTester tester,
    String route, {
    List<ServerProfile> profiles = demoProfiles,
    ClientFactory? factory,
    List<Override> overrides = const [],
    String? language,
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
      settings: AppSettings(startScreen: .transfers, language: language),
      overrides: overrides,
    );
    container.read(routerProvider).go(route);
    await tester.pumpAndSettle();
    return container;
  }

  DaemonOptions daemon(ProviderContainer container, String id) =>
      (container.read(serverSettingsProvider(id)).value! as DaemonSettings)
          .options;

  Future<ProviderContainer> openNas(
    WidgetTester tester,
    String part,
    _SettingsClient nas, {
    List<Override> overrides = const [],
    String? language,
  }) => open(
    tester,
    '/servers/nas/settings/$part',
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
    overrides: overrides,
    language: language,
  );

  Iterable<DaemonOptions> sent(_SettingsClient nas) => nas.commands
      .whereType<SetDaemonOptions>()
      .map((command) => command.options);

  // Opens a speed's dialog, saves it, and tells what it opened with.
  Future<String> editSpeed(
    WidgetTester tester,
    Finder field, {
    String? text,
  }) async {
    await tester.tap(field);
    await tester.pumpAndSettle();
    final input = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    final shown = tester.widget<TextField>(input).controller!.text;
    expect(
      find.descendant(of: input, matching: find.text('MB/s')),
      findsOneWidget,
    );
    if (text != null) await tester.enterText(input, text);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();
    return shown;
  }

  testWidgets('the daemon parts show their values, and a choice reaches the '
      'daemon at once', (tester) async {
    final container = await open(tester, '/servers/demo-nas/settings');

    expect(find.text('Port 51413 · encryption preferred'), findsOneWidget);
    expect(find.text('On · 412,803 entries'), findsOneWidget);

    await tester.tap(find.text('Network'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Required'));
    await tester.pumpAndSettle();

    expect(daemon(container, 'demo-nas').encryption, Encryption.required);
  });

  testWidgets('the port test tells IPv4 and IPv6 apart and says what to '
      'check when one is closed', (tester) async {
    await open(tester, '/servers/demo-nas/settings/network');

    await tester.tap(find.text('Test port'));
    await tester.pumpAndSettle();

    expect(find.text('IPv4 open'), findsOneWidget);
    expect(find.text('IPv6 closed'), findsOneWidget);
    expect(find.textContaining('port forwarding on the router'), findsOne);
  });

  testWidgets('a day joins the slow mode schedule by its button', (
    tester,
  ) async {
    // A Friday, so that the next start is near only once Saturday has joined.
    final container = await open(
      tester,
      '/servers/demo-nas/settings/speed',
      overrides: [
        clockProvider.overrideWithValue(() => DateTime(2026, 10, 23, 12)),
      ],
    );

    await tester.tap(find.text('Sa').first);
    await tester.pumpAndSettle();

    expect(daemon(container, 'demo-nas').slowDays, {1, 2, 3, 4, 5, 6});
    expect(find.textContaining('turns on'), findsOneWidget);
  });

  test('the next start of the slow mode skips the days without it', () {
    // A Wednesday at 08:10, the mode from 01:00; the Sunday between has
    // 25 hours where the clocks go back.
    final now = DateTime(2026, 10, 21, 8, 10);
    const from = Duration(hours: 1);

    expect(
      nextSlowStart(now, from, {1, 2, 3, 4, 5}),
      DateTime(2026, 10, 22, 1),
    );
    expect(nextSlowStart(now, from, {1}), DateTime(2026, 10, 26, 1));
    expect(
      nextSlowStart(now, const Duration(hours: 22), {3}),
      DateTime(2026, 10, 21, 22),
    );
    expect(nextSlowStart(now, from, const {}), isNull);
  });

  testWidgets("JDownloader's link list tells what a move starts and how long "
      'JDownloader waits before it moves links by itself, and its switches '
      'reach JDownloader', (tester) async {
    final container = await open(tester, '/servers/demo-computer/settings');
    JDownloaderOptions options() =>
        (container.read(serverSettingsProvider('demo-computer')).value!
                as JDownloaderSettings)
            .options;

    await tester.scrollUntilVisible(find.text('Watch the clipboard'), 300);
    await tester.pumpAndSettle();
    expect(find.text('LINK LIST'), findsOneWidget);
    expect(
      find.text(
        'When downloads stand still, JDownloader starts its whole queue',
      ),
      findsOneWidget,
    );
    expect(
      find.text('15 s after the last added link; unavailable ones stay'),
      findsOneWidget,
    );

    await tester.tap(find.text('Move links automatically'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start downloads after moving'));
    await tester.pumpAndSettle();
    expect(options().autoConfirm, isTrue);
    expect(options().startAfterMove, isFalse);
  });

  testWidgets('an account added through the dialog joins the list, and its '
      'switch reaches JDownloader', (tester) async {
    final container = await open(
      tester,
      '/servers/demo-computer/settings/accounts',
    );

    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'User'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'storage.example.com');
    await tester.enterText(find.byType(TextField).at(1), 'whiskers');
    await tester.enterText(find.byType(TextField).at(2), 'purr');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();

    expect(find.text('storage.example.com'), findsOneWidget);
    expect(find.text('The account expired on 10/2/2026'), findsOneWidget);

    await tester.tap(find.byType(Switch).at(1));
    await tester.pumpAndSettle();

    final accounts =
        (container.read(serverSettingsProvider('demo-computer')).value!
                as JDownloaderSettings)
            .accounts;
    expect(accounts.first.enabled, isFalse);
    expect(accounts.last.host, 'storage.example.com');
  });

  testWidgets('in Polish an account is valid in the neuter, unlike a '
      'certificate', (tester) async {
    await open(
      tester,
      '/servers/demo-computer/settings/accounts',
      language: 'pl',
    );

    expect(find.text('whiskers · ważne do 31.12.2026'), findsOneWidget);
  });

  testWidgets('a change the server refuses takes back its value and says '
      'why', (tester) async {
    final nas = _SettingsClient(refuse: true);
    await openNas(tester, 'downloading', nas);
    final start = find.widgetWithText(SwitchListTile, 'Start added torrents');
    expect(tester.widget<SwitchListTile>(start).value, isTrue);

    await tester.tap(start);
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(start).value, isTrue);
    expect(find.textContaining('read-only settings'), findsOneWidget);
    expect(nas.commands.single, isA<SetDaemonOptions>());
  });

  for (final (language, twentieth, quarter) in [
    ('en', '0.05', '0.25'),
    ('pl', '0,05', '0,25'),
  ]) {
    testWidgets('in "$language" a speed opens as exactly what the daemon '
        'holds, so saving it unchanged sends nothing, and no speed is no '
        'change', (tester) async {
      final nas = _SettingsClient(
        options: const DaemonOptions(
          downloadLimited: true,
          downloadLimit: 1000000000,
          slowDownloadLimit: 50000,
          slowUploadLimit: 250000,
        ),
      );
      await openNas(tester, 'speed', nas, language: language);
      final download = find.byIcon(Symbols.arrow_circle_down_rounded);
      final slowDown = find.byIcon(Symbols.arrow_downward_rounded);
      final slowUp = find.byIcon(Symbols.arrow_upward_rounded);

      expect(await editSpeed(tester, download), '1000');
      expect(await editSpeed(tester, slowDown), twentieth);
      expect(await editSpeed(tester, slowDown, text: '0'), twentieth);
      expect(sent(nas), isEmpty);

      expect(await editSpeed(tester, slowUp, text: '1,5'), quarter);
      expect(sent(nas).single.slowUploadLimit, 1500000);
    });
  }

  testWidgets('a server that goes away hides its settings, and a change it '
      'can no longer get is refused rather than held for later', (
    tester,
  ) async {
    final nas = _SettingsClient()
      ..results.addAll([
        const Snapshot(items: [], stats: ServerStats()),
        const TimedOut(),
      ]);
    final container = await openNas(tester, 'downloading', nas);
    final settings = container.read(serverSettingsProvider('nas').notifier);
    expect(find.text('Start added torrents'), findsOneWidget);

    nas.connectFailure = const TimedOut();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(container.read(sessionProvider('nas')).phase, SessionPhase.retrying);
    expect(find.text('Start added torrents'), findsNothing);
    expect(
      find.text('The settings come once the server is connected.'),
      findsOneWidget,
    );
    await expectLater(
      settings.change(
        const SetDaemonOptions(DaemonOptions(startAddedTorrents: false)),
      ),
      throwsA(isA<Unreachable>()),
    );
    expect(container.read(sessionProvider('nas')).queued, isEmpty);
    expect(nas.commands, isEmpty);
  });

  for (final refuse in [false, true]) {
    testWidgets('a change ${refuse ? 'refused' : 'carried out'} after its '
        'page is left ends quietly${refuse ? ' and still says why' : ''}', (
      tester,
    ) async {
      final nas = _SettingsClient(refuse: refuse)..gate = Completer();
      final container = await openNas(tester, 'downloading', nas);

      await tester.tap(
        find.widgetWithText(SwitchListTile, 'Start added torrents'),
      );
      await tester.pump();
      container.read(routerProvider).go('/transfers');
      await tester.pumpAndSettle();
      expect(container.exists(serverSettingsProvider('nas')), isFalse);
      nas.gate!.complete();
      await tester.pumpAndSettle();

      expect(nas.commands.single, isA<SetDaemonOptions>());
      expect(
        find.textContaining('read-only settings'),
        refuse ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('a wait the daemon holds between the steps shows as it is and '
      'steps from there down to never', (tester) async {
    final nas = _SettingsClient(
      options: const DaemonOptions(
        stalledQueueEnabled: true,
        stalledAfter: Duration(minutes: 3),
      ),
    );
    await openNas(tester, 'queue', nas);
    final stalled = find.widgetWithText(StepperRow, 'Idle after');
    Future<void> press(IconData icon) async {
      await tester.tap(
        find.descendant(of: stalled, matching: find.byIcon(icon)),
      );
      await tester.pumpAndSettle();
    }

    expect(
      find.descendant(of: stalled, matching: find.text('3 min')),
      findsOneWidget,
    );

    await press(Symbols.add_rounded);
    await press(Symbols.remove_rounded);
    await press(Symbols.remove_rounded);

    expect(
      [for (final options in sent(nas)) options.stalledAfter?.inMinutes],
      [8, 3, null],
    );
    expect(sent(nas).last.stalledQueueEnabled, isFalse);
    expect(
      find.descendant(of: stalled, matching: find.text('never')),
      findsOneWidget,
    );
  });

  testWidgets('the next scheduled start two days ahead is named by its day, '
      'also over the night the clocks go forward', (tester) async {
    final nas = _SettingsClient(
      options: const DaemonOptions(
        slowMode: false,
        slowSchedule: true,
        slowFrom: Duration(hours: 1),
        slowUntil: Duration(hours: 7),
        slowDays: {DateTime.monday},
      ),
    );
    // A Saturday; the clocks in the EU go forward in the night to Sunday.
    await openNas(
      tester,
      'speed',
      nas,
      overrides: [
        clockProvider.overrideWithValue(() => DateTime(2026, 3, 28, 12)),
      ],
    );

    expect(find.text('off · next on Monday at 01:00'), findsOneWidget);
  });
}

/// A daemon that takes the options it is given, or refuses them.
final class _SettingsClient extends FakeClient implements SettingsSource {
  new({
    DaemonOptions options = const DaemonOptions(
      downloadDir: '/downloads',
      incompleteDirEnabled: false,
      startAddedTorrents: true,
    ),
    this.refuse = false,
  }) : _settings = DaemonSettings(
         options: options,
         version: '4.1.3',
         rpcVersion: '6.0.1',
         jsonRpc: true,
       ),
       super(
         capabilities: const {Capability.startStop, Capability.serverSettings},
       );

  /// Whether every change of the options is refused.
  final bool refuse;

  /// Holds the answers to commands back until it completes.
  Completer<void>? gate;

  DaemonSettings _settings;

  @override
  Future<ServerSettings> settings() async => _settings;

  @override
  Future<void> execute(ClientCommand command) async {
    await super.execute(command);
    await gate?.future;
    if (command is SetDaemonOptions) {
      if (refuse) throw const ServerError('read-only settings');
      _settings = _settings.merge(command.options);
    }
  }
}
