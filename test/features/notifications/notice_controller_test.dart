import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/data/seen_items.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/notifications/notice_controller.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/notifications/notification_service.dart';

import '../sessions/fake_client.dart';

final _nas = ServerProfile(
  id: 'nas',
  name: 'NAS',
  connection: TransmissionConnection(
    addresses: [Uri.parse('http://192.168.1.20:9091/transmission/rpc')],
  ),
);

class _Profiles extends ProfilesNotifier {
  @override
  List<ServerProfile> build() => [_nas];
}

class _Settings extends SettingsNotifier {
  new(this._initial);

  final AppSettings _initial;

  @override
  AppSettings build() => _initial;
}

class _Notifications extends Fake implements NotificationService {
  final shown = <(String, String, NotificationChannel, String?)>[];

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required NotificationChannel channel,
    String? route,
  }) async => shown.add((title, body, channel, route));
}

class _Seen extends Fake implements SeenItemsStore {
  new(this.stored);

  Map<String, SeenItems> stored;
  int writes = 0;

  @override
  Map<String, SeenItems> read() => stored;

  @override
  Future<void> write(Map<String, SeenItems> seen) async {
    writes++;
    stored = {...seen};
  }
}

Snapshot _snapshot(List<DownloadItem> items) =>
    Snapshot(items: items, stats: const ServerStats());

void main() {
  late FakeClient client;
  late _Notifications notifications;
  late _Seen seen;
  late bool inFront;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    client = FakeClient();
    notifications = _Notifications();
    seen = _Seen(const {});
    inFront = false;
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  ProviderContainer start(
    FakeAsync async, {
    AppSettings settings = const AppSettings(language: 'en'),
    DateTime? now,
  }) {
    final start = now ?? DateTime(2026, 10, 20, 12);
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(_Profiles.new),
        settingsProvider.overrideWith(() => _Settings(settings)),
        appVisibilityProvider.overrideWithValue(ValueNotifier(false)),
        clientFactoryProvider.overrideWithValue(
          FakeClientFactory({'nas': client}),
        ),
        clockProvider.overrideWithValue(() => start.add(async.elapsed)),
        seenItemsProvider.overrideWithValue(seen),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    container.listen(allSessionsProvider, (_, _) {});
    NoticeController(container, notifications, inFront: () => inFront).start();
    async.flushMicrotasks();
    return container;
  }

  void poll(FakeAsync async, List<DownloadItem> items) {
    client.results.add(_snapshot(items));
    // The hidden refresh, then the batch's pause.
    async.elapse(const Duration(seconds: 22));
  }

  final downloading = [
    torrent('a', name: 'Alpha'),
    torrent('b', name: 'Bravo'),
  ];
  final finished = [
    torrent('a', name: 'Alpha', state: .seeding, progress: 1),
    torrent('b', name: 'Bravo', state: .seeding, progress: 1),
  ];

  test('tells a series in one notification, or each event alone', () {
    fakeAsync((async) {
      client.results.add(_snapshot(downloading));
      start(async);
      poll(async, finished);

      expect(notifications.shown, [
        (
          '2 downloads finished',
          'Alpha, Bravo',
          NotificationChannel.finished,
          '/transfers',
        ),
      ]);
    });

    notifications.shown.clear();
    client = FakeClient();
    fakeAsync((async) {
      client.results.add(_snapshot(downloading));
      start(
        async,
        settings: const AppSettings(language: 'en', groupSeries: false),
      );
      poll(async, finished);

      expect(notifications.shown.map((n) => (n.$1, n.$2)), [
        ('Download finished', 'Alpha · NAS'),
        ('Download finished', 'Bravo · NAS'),
      ]);
    });
  });

  test('keeps to the events chosen for each server and to quiet hours', () {
    fakeAsync((async) {
      client.results.add(_snapshot(downloading));
      start(
        async,
        settings: const AppSettings(
          language: 'en',
          notices: {
            'nas': {.error},
          },
        ),
      );
      poll(async, [
        torrent('a', name: 'Alpha', state: .seeding, progress: 1),
        torrent('b', name: 'Bravo', state: .error, errorText: 'No space'),
      ]);

      expect(notifications.shown, [
        (
          'No space in the download folder',
          'NAS',
          NotificationChannel.problems,
          '/attention',
        ),
      ]);
    });

    notifications.shown.clear();
    client = FakeClient();
    fakeAsync((async) {
      client.results.add(_snapshot(downloading));
      start(
        async,
        settings: const AppSettings(language: 'en', quietHours: true),
        now: DateTime(2026, 10, 20, 23, 30),
      );
      poll(async, finished);

      expect(notifications.shown, isEmpty, reason: 'it is 23:30');
    });
  });

  test('stays quiet while the user has Peercat in front', () {
    fakeAsync((async) {
      inFront = true;
      client.results.add(_snapshot(downloading));
      start(async);
      poll(async, finished);

      expect(notifications.shown, isEmpty);
    });
  });

  test('tells a lost connection only once it lasts, then its return', () {
    fakeAsync((async) {
      client.results.add(_snapshot(downloading));
      start(async);
      client.results.add(const Unreachable('Connection refused'));
      async.elapse(const Duration(seconds: 22));

      expect(notifications.shown, isEmpty, reason: 'one failure is a blip');

      client.connectFailure = const Unreachable('Connection refused');
      async.elapse(const Duration(seconds: 22));
      expect(notifications.shown.map((n) => n.$1), ['NAS does not answer']);

      client.connectFailure = null;
      async.elapse(const Duration(seconds: 22));
      expect(notifications.shown.map((n) => n.$1), [
        'NAS does not answer',
        'NAS answers again',
      ]);
    });
  });

  test('says nothing of a server that never answered, as no connection was '
      'lost', () {
    fakeAsync((async) {
      client.connectFailure = const Unreachable('Connection refused');
      start(async);
      async.elapse(const Duration(minutes: 10));

      expect(notifications.shown, isEmpty);
    });
  });

  test('sums up what changed since the last run and remembers what it saw', () {
    fakeAsync((async) {
      seen = _Seen({
        'nas': const SeenItems(other: {'a', 'b'}),
      });
      client.results.add(
        _snapshot([
          torrent('a', name: 'Alpha', state: .seeding, progress: 1),
          torrent('b', name: 'Bravo', state: .error, errorText: 'gone'),
          torrent('c', name: 'Echo'),
        ]),
      );
      start(async);
      async.elapse(const Duration(seconds: 2));

      expect(notifications.shown, [
        (
          'Since the last visit',
          'NAS: 1 finished, 1 with errors',
          NotificationChannel.summary,
          '/',
        ),
      ], reason: 'additions are off by default');

      async.elapse(const Duration(seconds: 30));
      expect(seen.writes, 1);
      expect(
        seen.stored['nas'],
        const SeenItems(done: {'a'}, failed: {'b'}, other: {'c'}),
      );
    });
  });

  test('stores what it saw only when that changed', () {
    fakeAsync((async) {
      seen = _Seen({
        'nas': const SeenItems(other: {'a', 'b'}),
      });
      client.results.add(_snapshot(downloading));
      start(async);
      async.elapse(const Duration(seconds: 32));

      expect(seen.writes, 0);

      poll(async, finished);
      async.elapse(const Duration(seconds: 30));

      expect(seen.writes, 1);
      expect(seen.stored['nas'], const SeenItems(done: {'a', 'b'}));
    });
  });
}
