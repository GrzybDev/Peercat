import 'dart:async';
import 'dart:collection';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/mobile/live_mode.dart';

import 'fake_client.dart';

final _nas = ServerProfile(
  id: 'nas',
  name: 'NAS',
  connection: TransmissionConnection(
    addresses: [Uri.parse('http://192.168.1.20:9091/transmission/rpc')],
  ),
);

/// Profiles and settings as the launch reads them.
class _Profiles extends ProfilesNotifier {
  @override
  List<ServerProfile> build() => [_nas];
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();

  @override
  void update(AppSettings Function(AppSettings settings) change) =>
      state = change(state);
}

/// A server that tells when something changed.
final class _Changing extends FakeClient implements ChangeSource {
  final _changes = StreamController<void>.broadcast();

  /// Tells the session that something changed.
  void change() => _changes.add(null);

  @override
  Stream<void> changes() => _changes.stream;
}

/// A server whose commands fail as the test decides, in turn; a null lets
/// one through.
final class _Failing extends FakeClient {
  final failures = Queue<ClientFailure?>();

  @override
  Future<void> execute(ClientCommand command) async {
    if (failures.isNotEmpty) {
      if (failures.removeFirst() case final failure?) throw failure;
    }
    await super.execute(command);
  }
}

/// A server whose connect waits until the test lets it answer or fail; as
/// with a real client, closing it does not stop a connect under way.
final class _Waiting extends FakeClient {
  final _answer = Completer<ClientFailure?>();

  /// Whether the client holds a connection.
  bool open = false;

  /// Lets the connect end.
  ///
  /// [failure] what it throws, or null to answer.
  void answer([ClientFailure? failure]) => _answer.complete(failure);

  @override
  Future<ServerInfo> connect() async {
    if (await _answer.future case final failure?) throw failure;
    open = true;
    return await super.connect();
  }

  @override
  Future<void> close() async {
    open = false;
    await super.close();
  }
}

/// Hands out the next client for each attempt, as the real factory makes a
/// new one each time.
final class _EachAttempt implements ClientFactory {
  new(this._clients);

  final List<FakeClient> _clients;
  var _made = 0;

  @override
  Future<DownloadClient> create(
    ServerProfile profile, {
    String? password,
    RouteListener? onRoute,
  }) async => _clients[_made++];
}

/// A server that asks for a password typed for the session and takes only
/// the right one.
final class _AskingFor implements ClientFactory {
  new(this._client, this._password);

  final FakeClient _client;
  final String _password;

  /// The password of each attempt, null when none was typed.
  final typed = <String?>[];

  @override
  Future<DownloadClient> create(
    ServerProfile profile, {
    String? password,
    RouteListener? onRoute,
  }) async {
    typed.add(password);
    if (password == null) throw const PasswordNeeded();
    _client.connectFailure = password == _password
        ? null
        : const Unauthorized();
    return _client;
  }
}

/// A session against [client] in fake time, kept alive the way the tray
/// keeps it while no screen shows it.
({ProviderContainer container, ValueNotifier<bool> visible}) _start(
  FakeAsync async,
  FakeClient client, {
  LiveMode? live,
  ClientFactory? factory,
}) {
  final visible = ValueNotifier(true);
  final start = DateTime.utc(2026, 10, 20, 12);
  final container = ProviderContainer(
    overrides: [
      profilesProvider.overrideWith(_Profiles.new),
      settingsProvider.overrideWith(_Settings.new),
      appVisibilityProvider.overrideWithValue(visible),
      clientFactoryProvider.overrideWithValue(
        factory ?? FakeClientFactory({'nas': client}),
      ),
      clockProvider.overrideWithValue(() => start.add(async.elapsed)),
      liveModeProvider.overrideWithValue(live),
    ],
    retry: (_, _) => null,
  );
  addTearDown(container.dispose);
  container.listen(sessionProvider('nas'), (_, _) {});
  return (container: container, visible: visible);
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('polls at the user interval in front, at the hidden interval in the '
      'tray and not at all in the background on a phone', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = FakeClient();
      final (:container, :visible) = _start(async, client);
      async.flushMicrotasks();
      expect(client.calls, ['connect', 'poll']);
      expect(
        container.read(sessionProvider('nas')).phase,
        SessionPhase.connected,
      );

      async.elapse(const Duration(seconds: 15));
      expect(client.polls, 4, reason: 'every 5 s in front');

      visible.value = false;
      async.elapse(const Duration(seconds: 50));
      expect(client.polls, 6, reason: 'every 20 s hidden in the tray');

      visible.value = true;
      async.elapse(Duration.zero);
      expect(client.polls, 7, reason: 'at once when shown with old data');
      expect(client.pollScopes, [
        for (var i = 0; i < 4; i++) PollScope.front,
        PollScope.hidden,
        PollScope.hidden,
        PollScope.front,
      ], reason: 'the tray asks for less');
    });

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    fakeAsync((async) {
      final client = FakeClient();
      final (container: _, :visible) = _start(async, client);
      async.flushMicrotasks();
      visible.value = false;
      async.elapse(const Duration(minutes: 30));
      expect(client.polls, 1, reason: 'no polls in the background');
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('on a phone live mode keeps polling in the background, less often '
      'on a metered network, and a check fetches once more', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    fakeAsync((async) {
      final client = FakeClient();
      final live = LiveMode()..running.value = true;
      final (:container, :visible) = _start(async, client, live: live);
      async.flushMicrotasks();
      visible.value = false;
      async.elapse(const Duration(seconds: 60));
      expect(client.polls, 3, reason: 'every 30 s while live');

      live.metered.value = true;
      async.elapse(const Duration(seconds: 120));
      expect(client.polls, 5, reason: 'every minute on a metered network');

      live.running.value = false;
      async.elapse(const Duration(minutes: 10));
      expect(client.polls, 6, reason: 'the poll already planned, then none');
      expect(async.pendingTimers, isEmpty);

      var fetched = false;
      unawaited(
        container
            .read(sessionProvider('nas').notifier)
            .refresh()
            .then((_) => fetched = true),
      );
      async.flushMicrotasks();
      expect((client.polls, fetched), (7, true));
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('keeps the last data while it tries again with growing pauses, and '
      'never retries refused credentials', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = FakeClient()
        ..results.addAll([
          Snapshot(items: [torrent('a')], stats: const ServerStats()),
          const Unreachable('Connection refused'),
        ]);
      final (:container, visible: _) = _start(async, client);
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 5));
      var session = container.read(sessionProvider('nas'));

      expect(session.phase, SessionPhase.retrying);
      expect(session.items.keys, ['a'], reason: 'the last data stays');
      expect(session.attempt, 1);

      client.connectFailure = const TimedOut();
      async.elapse(const Duration(seconds: 2));
      expect(container.read(sessionProvider('nas')).attempt, 2);
      async.elapse(const Duration(seconds: 3));
      expect(
        client.calls.where((call) => call == 'connect'),
        hasLength(2),
        reason: 'the second pause is 4 s',
      );

      client.connectFailure = const Unauthorized();
      async.elapse(const Duration(seconds: 1));
      session = container.read(sessionProvider('nas'));
      expect(session.phase, SessionPhase.unauthorized);
      final connects = client.calls.where((call) => call == 'connect').length;
      async.elapse(const Duration(minutes: 10));
      expect(
        client.calls.where((call) => call == 'connect'),
        hasLength(connects),
      );
    });
  });

  test('a password typed for the session that the server refuses is '
      'forgotten, and the server asks for one again', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = FakeClient();
      final factory = _AskingFor(client, 'right');
      final (:container, visible: _) = _start(async, client, factory: factory);
      final session = container.read(sessionProvider('nas').notifier);
      async.flushMicrotasks();
      expect(
        container.read(sessionProvider('nas')).phase,
        SessionPhase.needsPassword,
      );

      session.connectWith('wrong');
      async.flushMicrotasks();
      final refused = container.read(sessionProvider('nas'));
      expect(refused.phase, SessionPhase.needsPassword);
      expect(refused.failure, isA<Unauthorized>());

      session.retryNow();
      async.flushMicrotasks();
      expect(factory.typed, [null, 'wrong', null]);
      expect(
        container.read(sessionProvider('nas')).phase,
        SessionPhase.needsPassword,
      );

      session.connectWith('right');
      async.flushMicrotasks();
      expect(
        container.read(sessionProvider('nas')).phase,
        SessionPhase.connected,
      );
    });
  });

  test('unchanged items keep their identity across polls, so their rows do '
      'not rebuild', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = FakeClient()
        ..results.addAll([
          Snapshot(
            items: [torrent('a'), torrent('b', downloadRate: 1000000)],
            stats: const ServerStats(),
          ),
          Snapshot(
            items: [torrent('a'), torrent('b', downloadRate: 2000000)],
            stats: const ServerStats(),
          ),
        ]);
      final (:container, visible: _) = _start(async, client);
      async.flushMicrotasks();
      final first = container.read(sessionProvider('nas')).items;

      async.elapse(const Duration(seconds: 5));
      final second = container.read(sessionProvider('nas')).items;

      expect(second['a'], same(first['a']));
      expect(second['b'], isNot(same(first['b'])));
    });
  });

  test('averaged speeds follow the server over about half a minute, give '
      'the time left, drop to zero at once and can be turned off', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      Snapshot rate(int downloadRate) => Snapshot(
        items: [torrent('b', downloadRate: downloadRate)],
        stats: const ServerStats(),
      );
      final client = FakeClient()
        ..results.addAll([rate(1000000), rate(2000000), rate(0)]);
      final (:container, visible: _) = _start(async, client);
      async.flushMicrotasks();
      DownloadItem shown() =>
          container.read(sessionProvider('nas')).items['b']!;
      expect(shown().downloadRate, 1000000);

      async.elapse(const Duration(seconds: 5));
      expect(shown().downloadRate, 1154000);
      expect(shown().eta, const Duration(seconds: 500000000 ~/ 1154000));

      async.elapse(const Duration(seconds: 5));
      expect(shown().downloadRate, 0);

      client.results.add(rate(2000000));
      container
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(averageSpeeds: false));
      async.elapse(const Duration(seconds: 5));
      expect(shown().downloadRate, 2000000);
    });
  });

  test('a command given while the server is away waits for it, can be '
      'taken back and goes out once it answers; the routes tried are told', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = FakeClient()
        ..results.addAll([
          Snapshot(items: [torrent('a')], stats: const ServerStats()),
          const Unreachable('Connection refused'),
        ]);
      final factory = FakeClientFactory({'nas': client});
      final (:container, visible: _) = _start(async, client, factory: factory);
      final session = container.read(sessionProvider('nas').notifier);
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 5));
      client.connectFailure = const TimedOut();
      final stop = StopItems([const ItemId('nas', 'a')]);
      final start = StartItems([const ItemId('nas', 'a')]);

      session
        ..execute(stop).ignore()
        ..execute(start).ignore();
      async.flushMicrotasks();
      session.cancelQueued(start);
      factory.routeListeners['nas']!(
        'http://192.168.1.20:9091/transmission/rpc',
        RouteState.failed,
      );

      var state = container.read(sessionProvider('nas'));
      expect(state.phase, SessionPhase.retrying);
      expect(state.queued, [stop]);
      expect(state.routes, {
        'http://192.168.1.20:9091/transmission/rpc': RouteState.failed,
      });
      expect(client.commands, isEmpty);

      client.connectFailure = null;
      async.elapse(const Duration(seconds: 10));

      state = container.read(sessionProvider('nas'));
      expect(state.phase, SessionPhase.connected);
      expect(client.commands, [stop]);
      expect(state.queued, isEmpty);
    });
  });

  test('a server that tells of a change before the next attempt is back '
      'all the same, and what waits for it goes out', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = _Changing()
        ..results.addAll([
          Snapshot(items: [torrent('a')], stats: const ServerStats()),
          const Unreachable('Connection refused'),
        ]);
      final (:container, visible: _) = _start(async, client);
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 5));
      final stop = StopItems([const ItemId('nas', 'a')]);
      container.read(sessionProvider('nas').notifier).execute(stop).ignore();
      async.flushMicrotasks();

      client.change();
      async.elapse(const Duration(seconds: 1));

      final state = container.read(sessionProvider('nas'));
      expect(state.phase, SessionPhase.connected);
      expect(client.commands, [stop]);
      expect(state.queued, isEmpty);
    });
  });

  test('a replay that finds the server away again keeps what never reached '
      'it and sends that once the server is back', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = _Failing()
        ..results.addAll([
          Snapshot(
            items: [torrent('a'), torrent('b'), torrent('c')],
            stats: const ServerStats(),
          ),
          const Unreachable('Connection refused'),
        ]);
      final (:container, visible: _) = _start(async, client);
      final session = container.read(sessionProvider('nas').notifier);
      SessionState state() => container.read(sessionProvider('nas'));
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 5));
      final stop = StopItems([const ItemId('nas', 'a')]);
      final remove = RemoveItems([const ItemId('nas', 'b')], deleteData: false);
      final start = StartItems([const ItemId('nas', 'c')]);
      session
        ..execute(stop).ignore()
        ..execute(remove).ignore()
        ..execute(start).ignore();
      async.flushMicrotasks();

      client.failures.addAll([
        const ServerError('No such torrent'),
        const Unreachable('Connection refused', notConnected: true),
      ]);
      async.elapse(const Duration(seconds: 3));
      expect(state().phase, SessionPhase.retrying);
      expect(state().queued, [
        remove,
        start,
      ], reason: 'the refused stop is dropped, the rest never went out');
      expect(client.commands, isEmpty);

      client.failures.add(const TimedOut());
      async.elapse(const Duration(seconds: 2));
      expect(state().phase, SessionPhase.retrying);
      expect(state().queued, [
        start,
      ], reason: 'the removal may have reached the server');

      async.elapse(const Duration(seconds: 2));
      expect(state().phase, SessionPhase.connected);
      expect(state().queued, isEmpty);
      expect(client.commands, [start]);
    });
  });

  test('a held start the server finds nothing to move for is dropped: the '
      'session stays connected and what was held after it goes out', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = _Failing()
        ..results.addAll([
          Snapshot(
            items: [
              collectedPackage('c', serverId: 'nas'),
              torrent('a'),
            ],
            stats: const ServerStats(),
          ),
          const Unreachable('Connection refused'),
        ]);
      final (:container, visible: _) = _start(async, client);
      final session = container.read(sessionProvider('nas').notifier);
      SessionState state() => container.read(sessionProvider('nas'));
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 5));
      final start = StartItems([const ItemId('nas', 'c')]);
      final stop = StopItems([const ItemId('nas', 'a')]);
      session
        ..execute(start).ignore()
        ..execute(stop).ignore();
      async.flushMicrotasks();
      expect(state().queued, [start, stop]);

      client.failures.add(const NothingToStart());
      async.elapse(const Duration(seconds: 3));
      expect(state().phase, SessionPhase.connected);
      expect(state().queued, isEmpty);
      expect(client.commands, [stop]);

      async.elapse(const Duration(seconds: 12));
      expect(state().phase, SessionPhase.connected);
      expect(client.commands, [stop], reason: 'the start is not sent again');
    });
  });

  test('an attempt that a newer one replaced ends quietly: it neither throws '
      'the connected session back nor stays open', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final first = FakeClient()
        ..results.addAll([
          Snapshot(items: [torrent('a')], stats: const ServerStats()),
          const Unreachable('Connection refused'),
        ]);
      final timed = _Waiting();
      final tapped = _Waiting();
      final again = _Waiting();
      final (:container, visible: _) = _start(
        async,
        first,
        factory: _EachAttempt([first, timed, tapped, again]),
      );
      final session = container.read(sessionProvider('nas').notifier);
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 7));
      expect(
        container.read(sessionProvider('nas')).phase,
        SessionPhase.retrying,
      );

      session.retryNow();
      async.flushMicrotasks();
      session.retryNow();
      async.flushMicrotasks();
      again.answer();
      async.flushMicrotasks();
      timed.answer();
      tapped.answer(const TimedOut());
      async.elapse(const Duration(seconds: 12));

      expect(
        container.read(sessionProvider('nas')).phase,
        SessionPhase.connected,
      );
      expect(again.polls, 3);
      expect(again.open, isTrue);
      expect(timed.open, isFalse, reason: 'it connected after it was closed');
      expect(timed.polls + tapped.polls, 0);
    });
  });

  test('a command for a server that waits for the user fails at once, and '
      'what waited for it is dropped', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = FakeClient()
        ..results.addAll([
          Snapshot(items: [torrent('a')], stats: const ServerStats()),
          const Unreachable('Connection refused'),
        ]);
      final (:container, visible: _) = _start(async, client);
      final session = container.read(sessionProvider('nas').notifier);
      async
        ..flushMicrotasks()
        ..elapse(const Duration(seconds: 5));
      session.execute(StopItems([const ItemId('nas', 'a')])).ignore();
      async.flushMicrotasks();

      client.connectFailure = const Unauthorized();
      async.elapse(const Duration(seconds: 2));
      final state = container.read(sessionProvider('nas'));
      expect(state.phase, SessionPhase.unauthorized);
      expect(state.queued, isEmpty);

      Object? failure;
      unawaited(
        session
            .execute(StartItems([const ItemId('nas', 'a')]))
            .catchError((Object error) => failure = error),
      );
      async.flushMicrotasks();

      expect(failure, isA<Unauthorized>());
      expect(container.read(sessionProvider('nas')).queued, isEmpty);
      expect(client.commands, isEmpty);
    });
  });

  test('a command with no data from the server yet fails at once', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = FakeClient()..connectFailure = const TimedOut();
      final (:container, visible: _) = _start(async, client);
      async.flushMicrotasks();

      Object? failure;
      unawaited(
        container
            .read(sessionProvider('nas').notifier)
            .execute(StopItems([const ItemId('nas', 'a')]))
            .catchError((Object error) => failure = error),
      );
      async.flushMicrotasks();

      expect(failure, isA<Unreachable>());
    });
  });

  test('fetches the effect of a command soon after it', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    fakeAsync((async) {
      final client = FakeClient();
      final (:container, visible: _) = _start(async, client);
      async.flushMicrotasks();

      container
          .read(sessionProvider('nas').notifier)
          .execute(StopItems([const ItemId('nas', 'a')]))
          .ignore();
      async.elapse(const Duration(seconds: 1));

      expect(client.calls, ['connect', 'poll', 'execute', 'poll']);
    });
  });
}
