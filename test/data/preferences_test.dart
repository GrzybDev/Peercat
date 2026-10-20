import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/server.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

final _nas = ServerProfile(
  id: 'nas',
  name: 'NAS',
  connection: TransmissionConnection(
    addresses: [
      Uri.parse('http://192.168.1.20:9091/transmission/rpc'),
      Uri.parse('http://100.64.0.20:9091/transmission/rpc'),
    ],
    username: 'seed',
    pinnedCertificate: 'ab' * 32,
  ),
  askForPassword: true,
  pathMappings: const [PathMapping(remote: '/mnt/data', local: r'\\NAS\data')],
);

const _computer = ServerProfile(
  id: 'computer',
  name: 'computer',
  connection: MyJDownloaderConnection(
    email: 'user@example.com',
    deviceId: 'device-1',
    deviceName: 'JDownloader@PC',
    preferDirect: false,
  ),
  color: .raspberry,
);

final _local = ServerProfile(
  id: 'local',
  name: 'Local',
  connection: JDownloaderLocalConnection(
    address: Uri.parse('http://127.0.0.1:3128'),
  ),
  color: .slate,
);

/// Starts a container on preferences that hold [data], as the next launch
/// would see them.
Future<ProviderContainer> _launch([Map<String, Object> data = const {}]) async {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData(data);
  final container = ProviderContainer(
    overrides: [preferencesProvider.overrideWithValue(await loadPreferences())],
  );
  addTearDown(container.dispose);
  return container;
}

/// What the preferences hold after the writes so far.
Future<Map<String, Object>> _stored() async {
  final preferences = await loadPreferences();
  return {for (final key in preferences.keys) key: preferences.get(key)!};
}

void main() {
  test('server profiles keep their order, identity and addresses across '
      'launches', () async {
    final first = await _launch();
    first.read(profilesProvider.notifier)
      ..save(_nas)
      ..save(_computer)
      ..save(_local)
      ..move(2, 0)
      ..save(_computer.copyWith(name: 'Computer'))
      ..remove('nas');
    await pumpEventQueue();

    final next = await _launch(await _stored());

    expect(next.read(profilesProvider), [
      _local,
      _computer.copyWith(name: 'Computer'),
    ]);
    expect(next.read(profilesProvider)[1].monogram, 'C');
  });

  test('a Transmission profile keeps its addresses, user, pinned certificate '
      'and path mappings', () async {
    final first = await _launch();
    first.read(profilesProvider.notifier).save(_nas);
    await pumpEventQueue();

    final next = await _launch(await _stored());

    expect(next.read(profilesProvider), [_nas]);
  });

  test('profiles of kinds this version does not know are skipped', () async {
    final container = await _launch({
      PreferenceKeys.servers: jsonEncode([
        {
          'id': 'later',
          'name': 'qBittorrent',
          'connection': {'kind': 'qbittorrent', 'address': 'http://pc:8080'},
        },
        {
          'id': 'computer',
          'name': 'computer',
          'color': 'raspberry',
          'connection': {
            'kind': 'myJDownloader',
            'email': 'user@example.com',
            'deviceId': 'device-1',
            'deviceName': 'JDownloader@PC',
            'preferDirect': false,
          },
        },
      ]),
    });

    expect(container.read(profilesProvider), [_computer]);
  });

  test('settings survive a launch and fall back to defaults for values a '
      'newer or older version wrote', () async {
    final first = await _launch();
    first
        .read(settingsProvider.notifier)
        .update(
          (settings) => settings.copyWith(
            theme: .dark,
            startScreen: .transfers,
            refresh: const Duration(seconds: 2),
            defaultServers: {IntakeKind.magnet: 'nas'},
            sections: [.servers, .speed, .attention],
            hiddenSections: {.quickAdd},
            notices: {
              'nas': {.finished, .connection},
            },
            quietHours: true,
            quietTo: 6 * 60 + 30,
            groupSeries: false,
            startHidden: false,
            showShortcut: '',
            backgroundChecks: .hour,
            liveMode: true,
          ),
        );
    await pumpEventQueue();
    final stored = await _stored();
    final json = jsonDecode(
      stored[PreferenceKeys.settings]! as String,
    ) as Map<String, Object?>;
    json['density'] = 'microscopic';
    json['quietFrom'] = 9999;
    json['hiddenSections'] = ['attention', 'quickAdd'];
    json['backgroundChecks'] = 'everySecond';

    final next = await _launch({
      ...stored,
      PreferenceKeys.settings: jsonEncode(json),
    });
    final settings = next.read(settingsProvider);

    expect(settings.theme, ThemeChoice.dark);
    expect(settings.startScreen, StartScreen.transfers);
    expect(settings.refresh, const Duration(seconds: 2));
    expect(settings.defaultServers, {IntakeKind.magnet: 'nas'});
    expect(settings.density, Density.standard);
    // Sections the stored order lacks keep their default place after it,
    // and the attention section cannot be hidden.
    expect(settings.sections, [
      DashboardSection.servers,
      DashboardSection.speed,
      DashboardSection.attention,
      DashboardSection.active,
      DashboardSection.finished,
      DashboardSection.quickAdd,
    ]);
    expect(settings.hiddenSections, {DashboardSection.quickAdd});
    expect(settings.noticesOf('nas'), {
      NoticeKind.finished,
      NoticeKind.connection,
    });
    expect(settings.noticesOf('seedbox'), NoticeKind.defaults);
    expect(
      (settings.quietHours, settings.quietFrom, settings.quietTo),
      (true, 23 * 60, 6 * 60 + 30),
      reason: 'an impossible start falls back to 23:00',
    );
    expect(settings.isQuiet(DateTime(2026, 10, 20, 23, 30)), isTrue);
    expect(settings.isQuiet(DateTime(2026, 10, 21, 6, 29)), isTrue);
    expect(settings.isQuiet(DateTime(2026, 10, 21, 6, 30)), isFalse);
    expect(settings.groupSeries, isFalse);
    expect(settings.summaryAfterReturn, isTrue);
    expect(settings.startHidden, isFalse);
    expect(settings.showShortcut, isEmpty, reason: 'turned off');
    expect(const AppSettings().showShortcut, 'Ctrl+Alt+P');
    expect(
      settings.backgroundChecks,
      BackgroundPeriod.quarterHour,
      reason: 'an unknown period falls back to the default',
    );
    expect(settings.liveMode, isTrue);
  });

  test('unreadable settings start from the defaults', () async {
    final container = await _launch({PreferenceKeys.settings: '{not json'});

    expect(container.read(settingsProvider).theme, ThemeChoice.system);
    expect(container.read(settingsProvider).addRightAway, isFalse);
  });

  test('the folders chosen when adding are kept per server, newest first, '
      'without repeats and at most eight', () async {
    final first = await _launch();
    final history = first.read(folderHistoryProvider.notifier);
    for (var i = 0; i < 9; i++) {
      history.remember('nas', '/data/$i');
    }
    history
      ..remember('nas', '/data/5')
      ..remember('seedbox', '/home/seed');
    await pumpEventQueue();

    final next = await _launch(await _stored());
    expect(next.read(folderHistoryProvider), {
      'nas': [
        '/data/5',
        '/data/8',
        '/data/7',
        '/data/6',
        '/data/4',
        '/data/3',
        '/data/2',
        '/data/1',
      ],
      'seedbox': ['/home/seed'],
    });
  });
}
