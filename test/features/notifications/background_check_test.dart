import 'dart:async';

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
import 'package:peercat/features/notifications/background_check.dart';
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
  final shown = <(String, String)>[];

  /// How long the service takes to start before it shows anything, as on a
  /// check that starts it lazily.
  Duration starting = Duration.zero;

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
    required NotificationChannel channel,
    String? route,
  }) async {
    await Future<void>.delayed(starting);
    shown.add((title, body));
  }
}

class _Seen extends Fake implements SeenItemsStore {
  new(this.stored);

  Map<String, SeenItems> stored;

  @override
  Map<String, SeenItems> read() => stored;

  @override
  Future<void> write(Map<String, SeenItems> seen) async => stored = {...seen};
}

Snapshot _snapshot(List<DownloadItem> items) =>
    Snapshot(items: items, stats: const ServerStats());

void main() {
  late FakeClient client;
  late _Notifications notifications;
  late _Seen seen;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    client = FakeClient();
    notifications = _Notifications();
    seen = _Seen({
      'nas': const SeenItems(other: {'a', 'b'}),
    });
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  ProviderContainer container(
    FakeAsync async, {
    AppSettings settings = const AppSettings(language: 'en'),
  }) {
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(_Profiles.new),
        settingsProvider.overrideWith(() => _Settings(settings)),
        appVisibilityProvider.overrideWithValue(ValueNotifier(false)),
        clientFactoryProvider.overrideWithValue(
          FakeClientFactory({'nas': client}),
        ),
        clockProvider.overrideWithValue(
          () => DateTime(2026, 10, 20, 12).add(async.elapsed),
        ),
        seenItemsProvider.overrideWithValue(seen),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    return container;
  }

  Duration? check(FakeAsync async, BackgroundCheck check) {
    Duration? next;
    unawaited(check.run().then((value) => next = value));
    async.elapse(const Duration(seconds: 5));
    return next;
  }

  test('a check of its own tells each download finished since the last '
      'look and comes again soon while something is underway', () {
    fakeAsync((async) {
      final app = container(async);
      client.results.add(
        _snapshot([
          torrent('a', name: 'Alpha', state: .seeding, progress: 1),
          torrent('b', name: 'Bravo'),
        ]),
      );
      final notices = NoticeController(
        app,
        notifications,
        inFront: () => false,
        summarize: false,
      )..start();

      final next = check(async, BackgroundCheck(app, notices));

      expect(notifications.shown, [('Download finished', 'Alpha · NAS')]);
      expect(next, const Duration(minutes: 15));
      expect(seen.stored['nas']!.done, {'a'});
      expect(client.polls, 1);
    });
  });

  test('a check ends only once its notifications are shown, as Android '
      'ends its engine right after it', () {
    fakeAsync((async) {
      final app = container(async);
      client.results.add(
        _snapshot([torrent('a', name: 'Alpha', state: .seeding, progress: 1)]),
      );
      notifications.starting = const Duration(seconds: 1);
      final notices = NoticeController(
        app,
        notifications,
        inFront: () => false,
        summarize: false,
      )..start();

      List<(String, String)>? shownAtTheEnd;
      unawaited(
        BackgroundCheck(
          app,
          notices,
        ).run().then((_) => shownAtTheEnd = [...notifications.shown]),
      );
      async.elapse(const Duration(seconds: 5));

      expect(shownAtTheEnd, [('Download finished', 'Alpha · NAS')]);
    });
  });

  test('with nothing underway the next check comes in an hour', () {
    fakeAsync((async) {
      final app = container(async);
      client.results.add(
        _snapshot([
          torrent('a', state: .seeding, progress: 1),
          torrent('b', state: .stopped),
        ]),
      );
      final notices = NoticeController(
        app,
        notifications,
        inFront: () => false,
        summarize: false,
      )..start();

      expect(
        check(async, BackgroundCheck(app, notices)),
        const Duration(hours: 1),
      );
    });
  });

  test('in the running app a check fetches each server once more', () {
    fakeAsync((async) {
      final app = container(async);
      client.results.add(
        _snapshot([torrent('a', name: 'Alpha'), torrent('b')]),
      );
      final notices = NoticeController(app, notifications, inFront: () => false)
        ..start();
      app.listen(allSessionsProvider, (_, _) {});
      async.elapse(const Duration(seconds: 5));
      expect(client.polls, 1);

      client.results.add(
        _snapshot([
          torrent('a', name: 'Alpha', state: .seeding, progress: 1),
          torrent('b'),
        ]),
      );
      final next = check(async, BackgroundCheck(app, notices));

      expect(client.polls, 2);
      expect(notifications.shown, [('Download finished', 'Alpha · NAS')]);
      expect(next, const Duration(minutes: 15));
    });
  });

  test('in the running app a check reaches a server again that did not answer '
      'when the app started', () {
    fakeAsync((async) {
      final app = container(async);
      client.connectFailure = const TimedOut();
      final notices = NoticeController(
        app,
        notifications,
        inFront: () => false,
        summarize: false,
      )..start();
      app.listen(allSessionsProvider, (_, _) {});
      async.elapse(const Duration(minutes: 15));
      expect(client.calls, ['connect'], reason: 'nothing retries in between');

      client.connectFailure = null;
      client.results.add(
        _snapshot([torrent('a', name: 'Alpha', state: .seeding, progress: 1)]),
      );
      check(async, BackgroundCheck(app, notices));

      expect(notifications.shown, [('Download finished', 'Alpha · NAS')]);
    });
  });

  test('no check is planned without a server to tell about or with checks '
      'off', () {
    const settings = AppSettings(backgroundChecks: .hour);

    expect(
      BackgroundCheck.periodFor(settings, [_nas]),
      const Duration(hours: 1),
    );
    expect(
      BackgroundCheck.periodFor(settings.copyWith(notices: {'nas': const {}}), [
        _nas,
      ]),
      isNull,
    );
    expect(
      BackgroundCheck.periodFor(settings.copyWith(backgroundChecks: .off), [
        _nas,
      ]),
      isNull,
    );
    expect(BackgroundCheck.periodFor(settings, const []), isNull);
  });
}
