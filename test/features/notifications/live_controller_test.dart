import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/notifications/live_controller.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/mobile/live_mode.dart';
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

  @override
  void update(AppSettings Function(AppSettings settings) change) =>
      state = change(state);
}

class _Notifications extends Fake implements NotificationService {
  bool permitted = true;
  bool grants = true;
  int asked = 0;

  @override
  Future<bool> isPermitted() async => permitted;

  @override
  Future<bool> requestPermission() async {
    asked++;
    return permitted = grants;
  }
}

Snapshot _snapshot(List<DownloadItem> items, {int downloadRate = 0}) =>
    Snapshot(
      items: items,
      stats: ServerStats(downloadRate: downloadRate),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.grzyb.peercat/live');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late FakeClient client;
  late _Notifications notifications;
  late ValueNotifier<bool> visible;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls = [];
    client = FakeClient();
    notifications = _Notifications();
    visible = ValueNotifier(true);
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  // What the service tells the app, as LiveService does.
  void send(FakeAsync async, String method, [Object? arguments]) {
    unawaited(
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, arguments)),
        (_) {},
      ),
    );
    async.flushMicrotasks();
  }

  ProviderContainer start(FakeAsync async, AppSettings settings) {
    final live = LiveMode();
    final container = ProviderContainer(
      overrides: [
        profilesProvider.overrideWith(_Profiles.new),
        settingsProvider.overrideWith(() => _Settings(settings)),
        appVisibilityProvider.overrideWithValue(visible),
        clientFactoryProvider.overrideWithValue(
          FakeClientFactory({'nas': client}),
        ),
        clockProvider.overrideWithValue(
          () => DateTime(2026, 10, 20, 12).add(async.elapsed),
        ),
        liveModeProvider.overrideWithValue(live),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    container.listen(allSessionsProvider, (_, _) {});
    LiveController(container, live, notifications).start();
    async.elapse(Duration.zero);
    return container;
  }

  test('runs while something is underway, tells what downloads, and stops '
      'once nothing is', () {
    fakeAsync((async) {
      client.results.add(
        _snapshot([
          torrent('a', downloadRate: 2000000),
          torrent('b', state: .queued),
        ], downloadRate: 2000000),
      );
      start(async, const AppSettings(language: 'en', liveMode: true));

      expect(calls.map((call) => call.method), ['show']);
      final shown = Map<String, String>.from(calls.single.arguments as Map);
      // Numbers keep their units on the same line.
      shown['body'] = shown['body']!.replaceAll(RegExp(r'\s'), ' ');
      expect(shown, {
        'channel': 'Live mode',
        'title': '1 active',
        'body': '↓ 2.0 MB/s · ↑ 0 kB/s',
        'stop': 'Stop',
      });

      send(async, 'state', {'running': true, 'metered': false});
      client.results.add(
        _snapshot([
          torrent('a', state: .seeding, progress: 1),
          torrent('b', state: .stopped),
        ]),
      );
      async.elapse(const Duration(seconds: 6));

      expect(calls.map((call) => call.method), ['show', 'stop']);
    });
  });

  test('asks for notifications when turned on, runs only with them, and its '
      'own stop button turns it off', () {
    fakeAsync((async) {
      notifications
        ..permitted = false
        ..grants = false;
      client.results.add(_snapshot([torrent('a')]));
      final container = start(async, const AppSettings(language: 'en'));

      container
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(liveMode: true));
      async.flushMicrotasks();
      expect(notifications.asked, 1);
      expect(calls, isEmpty, reason: 'notifications are not allowed');

      // The user allows them in the system's settings and comes back.
      notifications.permitted = true;
      visible
        ..value = false
        ..value = true;
      async.flushMicrotasks();
      expect(calls.map((call) => call.method), ['show']);

      send(async, 'stopped');
      expect(container.read(settingsProvider).liveMode, isFalse);
    });
  });
}
