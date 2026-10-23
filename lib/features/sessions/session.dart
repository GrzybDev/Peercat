import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart'
    show NotifierProviderFamily, ProviderFamily;
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/client_factory.dart';
import 'package:peercat/features/sessions/speed_history.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/mobile/live_mode.dart';

/// Where the connection to a server stands.
enum SessionPhase {
  /// Connecting for the first time.
  connecting,

  /// Connected; the data is fresh.
  connected,

  /// The connection was lost and is tried again.
  retrying,

  /// The server wants a password that is not kept.
  needsPassword,

  /// The server refused the credentials; trying again could lock them out.
  unauthorized,

  /// My.JDownloader needs signing in again.
  needsSignIn,

  /// The server's certificate is not trusted yet.
  untrusted,
}

/// What Peercat knows about one server at the moment.
@immutable
final class const SessionState({
  /// Where the connection stands.
  required final SessionPhase phase,

  /// What the server is and can do, once connected.
  final ServerInfo? info,

  /// The server's items by their id on the server, in the server's order.
  final Map<String, DownloadItem> items = const {},

  /// The server-wide numbers.
  final ServerStats stats = const ServerStats(),

  /// What needs a person on this server.
  final List<AttentionItem> attention = const [],

  /// When the data was last fetched.
  final DateTime? updatedAt,

  /// Why the last request failed, while the phase is not connected.
  final Object? failure,

  /// How many attempts in a row have failed.
  final int attempt = 0,

  /// When the next attempt starts, while retrying.
  final DateTime? retryAt,

  /// How each route fared in the latest attempt to connect, by the route
  /// as the profile writes it.
  final Map<String, RouteState> routes = const {},

  /// The commands given while the server was away, sent once it is back.
  final List<ClientCommand> queued = const [],
}) {
  /// Creates the state.
  this;

  /// Whether the data is current.
  bool get isConnected => phase == .connected;

  /// Whether the server has ever answered in this session.
  bool get hasData => updatedAt != null;

  /// Returns the state with the given values replaced.
  ///
  /// [phase] where the connection stands.
  /// [info] what the server is.
  /// [items] the items.
  /// [stats] the server-wide numbers.
  /// [attention] what needs a person.
  /// [updatedAt] when the data was fetched.
  /// [failure] why the last request failed; cleared when null.
  /// [attempt] the failed attempts in a row.
  /// [retryAt] when the next attempt starts; cleared when null.
  /// [routes] how each route fared.
  /// [queued] the commands waiting for the server.
  SessionState copyWith({
    SessionPhase? phase,
    ServerInfo? info,
    Map<String, DownloadItem>? items,
    ServerStats? stats,
    List<AttentionItem>? attention,
    DateTime? updatedAt,
    Object? failure,
    int? attempt,
    DateTime? retryAt,
    Map<String, RouteState>? routes,
    List<ClientCommand>? queued,
  }) => SessionState(
    phase: phase ?? this.phase,
    info: info ?? this.info,
    items: items ?? this.items,
    stats: stats ?? this.stats,
    attention: attention ?? this.attention,
    updatedAt: updatedAt ?? this.updatedAt,
    failure: failure,
    attempt: attempt ?? this.attempt,
    retryAt: retryAt,
    routes: routes ?? this.routes,
    queued: queued ?? this.queued,
  );
}

/// Tells the time; tests replace it.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The live connection to each server, by profile id.
final NotifierProviderFamily<SessionNotifier, SessionState, String>
sessionProvider = NotifierProvider.family(SessionNotifier.new);

/// The speeds each server reported, by profile id.
final ProviderFamily<SpeedHistory, String> speedHistoryProvider =
    Provider.family((ref, id) {
      final history = SpeedHistory();
      ref.onDispose(history.dispose);
      return history;
    });

/// Keeps one server's data fresh: connects, polls on a schedule that follows
/// whether Peercat is in front, and tries again after failures.
///
/// In front the data refreshes at the user's interval. Hidden on a desktop
/// it refreshes at the slower hidden interval, for the tray and
/// notifications; in the background on a phone it stops, unless live mode
/// runs. Refused credentials and an untrusted certificate are never retried
/// by themselves.
class SessionNotifier extends Notifier<SessionState> {
  /// Creates the session.
  ///
  /// [serverId] the server profile's id.
  new(this.serverId);

  /// The server profile's id.
  final String serverId;

  // A command's effect is fetched soon after it, not at the next tick.
  static const _afterCommand = Duration(milliseconds: 600);
  static const _maxBackoff = Duration(seconds: 60);
  // Live mode on a phone polls less often than the screen does, and less
  // again on a metered network.
  static const _live = Duration(seconds: 30);
  static const _liveMetered = Duration(seconds: 60);
  static const _averaging = Duration(seconds: 30);

  int _generation = 0;
  int _attempts = 0;
  final _averages = <String, ({double down, double up})>{};
  DownloadClient? _client;
  Timer? _timer;
  StreamSubscription<void>? _changes;
  bool _polling = false;
  bool _pollAgain = false;
  String? _password;

  /// The connected client, for what only some kinds of servers offer; null
  /// until the session has connected.
  DownloadClient? get client => _client;

  @override
  SessionState build() {
    final generation = ++_generation;
    final profile = ref.watch(
      profilesProvider.select(
        (profiles) => profiles.firstWhereOrNull((p) => p.id == serverId),
      ),
    );
    final visibility = ref.watch(appVisibilityProvider);
    void onVisibility() => _onVisibility(generation);
    visibility.addListener(onVisibility);
    ref
      ..listen(
        settingsProvider.select((s) => (s.refresh, s.hiddenRefresh)),
        (_, _) => _scheduleNext(generation),
      )
      ..onDispose(() {
        visibility.removeListener(onVisibility);
        _stop();
      });
    if (profile == null) return const SessionState(phase: .connecting);
    scheduleMicrotask(() => _connect(generation, profile));
    return const SessionState(phase: .connecting);
  }

  /// Carries out a command and fetches its effect soon after; while the
  /// server is away after it answered once and the session tries to reach
  /// it again, the command waits for it to come back.
  ///
  /// [command] what to do.
  Future<void> execute(ClientCommand command) async {
    if (!state.isConnected) {
      if (!state.hasData) throw const Unreachable('Not connected');
      if (state.phase
          case .needsPassword || .unauthorized || .needsSignIn || .untrusted) {
        throw switch (state.failure) {
          final ClientFailure failure => failure,
          _ => const Unreachable('Not connected'),
        };
      }
      state = _keeping(queued: [...state.queued, command]);
      return;
    }
    final client = _requireClient();
    await client.execute(command);
    _pollSoon(_afterCommand);
  }

  /// Drops a command that waits for the server to come back.
  ///
  /// [command] the command.
  void cancelQueued(ClientCommand command) => state = _keeping(
    queued: [
      for (final queued in state.queued)
        if (!identical(queued, command)) queued,
    ],
  );

  /// Adds a link or a file and fetches the new item soon after.
  ///
  /// [request] what to add.
  Future<AddResult> add(AddRequest request) async {
    final result = await _requireClient().add(request);
    _pollSoon(_afterCommand);
    return result;
  }

  /// Fetches an item's details.
  ///
  /// [id] the item.
  /// [scope] the part that is shown.
  Future<ItemDetails> details(ItemId id, {DetailsScope scope = .all}) =>
      _requireClient().details(id, scope: scope);

  /// Fetches the magnet links of torrents in one request.
  ///
  /// [ids] the torrents.
  ///
  /// Returns the link of each torrent the server still has; a server without
  /// torrents has none.
  Future<Map<ItemId, String>> magnetLinks(List<ItemId> ids) async =>
      switch (_requireClient()) {
        final MagnetLinkSource source => await source.magnetLinks(ids),
        _ => const {},
      };

  /// Connects again at once, ending a wait between attempts.
  void retryNow() {
    final profile = _profile;
    if (profile == null) return;
    _timer?.cancel();
    // A server away stays away, with its banner, while the attempt runs.
    state = state.copyWith(
      phase: state.phase == .retrying ? null : .connecting,
      attempt: state.attempt,
    );
    unawaited(_connect(_generation, profile));
  }

  /// Fetches the server's state once now, connecting first when needed, as
  /// a check in the background does; completes when it is fetched.
  Future<void> refresh() async {
    final profile = _profile;
    if (profile == null) return;
    switch (state.phase) {
      case .connected:
        await _poll(_generation);
      case .connecting || .retrying:
        _timer?.cancel();
        await _connect(_generation, profile);
      case .needsPassword || .unauthorized || .needsSignIn || .untrusted:
    }
  }

  /// Connects with a password typed for this session; one the server refuses
  /// is forgotten, and the session asks for it again.
  ///
  /// [password] the password.
  void connectWith(String password) {
    _password = password;
    retryNow();
  }

  ServerProfile? get _profile => ref
      .read(profilesProvider)
      .firstWhereOrNull((profile) => profile.id == serverId);

  DownloadClient _requireClient() =>
      _client ?? (throw const Unreachable('Not connected'));

  Future<void> _connect(int generation, ServerProfile profile) async {
    final attempt = ++_attempts;
    // An attempt started meanwhile, as by [retryNow], takes over; this one
    // then ends without a word.
    bool current() => generation == _generation && attempt == _attempts;
    _closeClient();
    void onRoute(String route, RouteState routeState) {
      if (current()) {
        state = _keeping(routes: {...state.routes, route: routeState});
      }
    }

    try {
      final client = await ref
          .read(clientFactoryProvider)
          .create(profile, password: _password, onRoute: onRoute);
      if (!current()) {
        unawaited(client.close());
        return;
      }
      _client = client;
      if (state.routes.isNotEmpty) state = _keeping(routes: const {});
      final info = await client.connect();
      if (!current()) {
        // Closing does not stop a connect under way, which may have opened a
        // connection since.
        unawaited(client.close());
        return;
      }
      state = state.copyWith(info: info, attempt: state.attempt);
      await _poll(generation);
    } on PasswordNeeded {
      if (current()) _settle(generation, .needsPassword);
    } on SignInNeeded {
      if (current()) _settle(generation, .needsSignIn);
    } on ClientFailure catch (failure) {
      if (current()) _fail(generation, failure);
    }
  }

  // Whether a request through [client] still speaks for the session, which
  // a newer attempt or build may have handed to a client of its own.
  bool _holds(int generation, DownloadClient client) =>
      generation == _generation && identical(client, _client);

  Future<void> _poll(int generation) async {
    final client = _client;
    if (client == null || generation != _generation) return;
    if (_polling) {
      _pollAgain = true;
      return;
    }
    _polling = true;
    _timer?.cancel();
    var failed = false;
    try {
      final snapshot = await client.poll(scope: _visible ? .front : .hidden);
      if (!_holds(generation, client)) return;
      _publish(snapshot);
      _listenForChanges(generation, client);
    } on ClientFailure catch (failure) {
      if (!_holds(generation, client)) return;
      failed = true;
      _fail(generation, failure);
    } finally {
      _polling = false;
      if (generation == _generation && !failed) {
        if (_pollAgain) {
          _pollAgain = false;
          unawaited(_poll(generation));
        } else {
          _scheduleNext(generation);
        }
      }
    }
    // Any poll that ends an outage sends what waited, not only a reconnect's:
    // a server that tells of a change can be back before the next attempt.
    if (!failed) await _sendQueued(generation, client);
  }

  void _publish(Snapshot snapshot) {
    final now = ref.read(clockProvider)();
    final previous = state.items;
    final average = ref.read(settingsProvider).averageSpeeds;
    final since = state.updatedAt == null
        ? null
        : now.difference(state.updatedAt!);
    final items = <String, DownloadItem>{};
    for (final reported in snapshot.items) {
      final item = average ? _averaged(reported, since) : reported;
      final known = previous[item.id.nativeId];
      // Unchanged items keep their identity, so their rows do not rebuild.
      items[item.id.nativeId] = known == item ? known! : item;
    }
    _averages.removeWhere((id, _) => !average || !items.containsKey(id));
    ref.read(speedHistoryProvider(serverId)).add((
      at: now,
      down: snapshot.stats.downloadRate,
      up: snapshot.stats.uploadRate,
    ));
    state = SessionState(
      phase: .connected,
      info: state.info,
      items: items,
      stats: snapshot.stats,
      attention: snapshot.attention,
      updatedAt: now,
      routes: state.routes,
      queued: state.queued,
    );
  }

  // Each command goes out once; one the server refuses now, as for an item
  // removed meanwhile or a start with nothing left to move, is dropped like
  // the others. Once the server is away again, those not sent wait for it
  // again.
  Future<void> _sendQueued(int generation, DownloadClient client) async {
    final queued = state.queued;
    if (queued.isEmpty || generation != _generation || !state.isConnected) {
      return;
    }
    state = _keeping(queued: const []);
    void wait(Iterable<ClientCommand> unsent) {
      if (generation == _generation) {
        state = _keeping(queued: [...unsent, ...state.queued]);
      }
    }

    for (final (index, command) in queued.indexed) {
      if (!_holds(generation, client)) {
        wait(queued.skip(index));
        return;
      }
      try {
        await client.execute(command);
      } on ClientFailure catch (failure) {
        if (failure
            case ServerError() ||
                Unsupported() ||
                ProtocolError() ||
                NothingToStart()) {
          continue;
        }
        // A change whose connection broke under it may have been carried
        // out, so only one that never reached the server goes out again.
        final mayHaveReached = switch (failure) {
          Unreachable(:final notConnected) => !notConnected,
          TimedOut() => true,
          _ => false,
        };
        wait(queued.skip(mayHaveReached ? index + 1 : index));
        if (_holds(generation, client)) _fail(generation, failure);
        return;
      }
    }
    if (_holds(generation, client)) _pollSoon(_afterCommand);
  }

  // Unlike [SessionState.copyWith], keeps the failure and the retry time.
  SessionState _keeping({
    Map<String, RouteState>? routes,
    List<ClientCommand>? queued,
  }) => state.copyWith(
    attempt: state.attempt,
    failure: state.failure,
    retryAt: state.retryAt,
    routes: routes,
    queued: queued,
  );

  // An exponential mean of the reported speeds, with the time left worked
  // out from it; an item that stops shows zero at once.
  DownloadItem _averaged(DownloadItem item, Duration? since) {
    final id = item.id.nativeId;
    if (item.downloadRate == 0 && item.uploadRate == 0) {
      _averages.remove(id);
      return item;
    }
    final last = _averages[id];
    final weight = last == null || since == null
        ? 1.0
        : 1 - exp(-since.inMilliseconds / _averaging.inMilliseconds);
    final down =
        (last?.down ?? 0) + (item.downloadRate - (last?.down ?? 0)) * weight;
    final up = (last?.up ?? 0) + (item.uploadRate - (last?.up ?? 0)) * weight;
    _averages[id] = (down: down, up: up);
    // Whole kilobytes keep a steady item equal from poll to poll.
    final downloadRate = (down / 1000).round() * 1000;
    final left = (item.sizeBytes ?? 0) - (item.doneBytes ?? 0);
    return item.withSpeeds(
      downloadRate: downloadRate,
      uploadRate: (up / 1000).round() * 1000,
      eta: item.state == .downloading && downloadRate > 0 && left > 0
          ? Duration(seconds: left ~/ downloadRate)
          : item.eta,
    );
  }

  // What waits for the server is dropped, as only the user can bring it
  // back now.
  void _settle(int generation, SessionPhase phase, [Object? failure]) {
    if (generation != _generation) return;
    _closeClient();
    state = state.copyWith(phase: phase, failure: failure, queued: const []);
  }

  void _fail(int generation, ClientFailure failure) {
    if (generation != _generation) return;
    switch (failure) {
      case Unauthorized() when _password != null:
        _password = null;
        _settle(generation, .needsPassword, failure);
      case Unauthorized():
        _settle(generation, .unauthorized, failure);
      case UntrustedCertificate():
        _settle(generation, .untrusted, failure);
      default:
        final attempt = state.attempt + 1;
        final wait = switch (failure) {
          RateLimited(:final retryAfter?) => retryAfter,
          _ => Duration(
            seconds: min(1 << min(attempt, 6), _maxBackoff.inSeconds),
          ),
        };
        final hidden = _cadence();
        final delay = hidden != null && hidden > wait && !_visible
            ? hidden
            : wait;
        final now = ref.read(clockProvider)();
        state = state.copyWith(
          phase: state.hasData ? .retrying : .connecting,
          failure: failure,
          attempt: attempt,
          retryAt: now.add(delay),
        );
        _timer?.cancel();
        if (!_visible && hidden == null) return;
        _timer = Timer(delay, () {
          final profile = _profile;
          if (profile != null) unawaited(_connect(generation, profile));
        });
    }
  }

  bool get _visible => ref.read(appVisibilityProvider).value;

  /// The time between polls now, or null when polling stops.
  Duration? _cadence() {
    final settings = ref.read(settingsProvider);
    if (_visible) return settings.refresh;
    if (!_isDesktop) {
      final live = ref.read(liveModeProvider);
      if (live == null || !live.running.value) return null;
      return live.metered.value ? _liveMetered : _live;
    }
    return switch (settings.hiddenRefresh) {
      .seconds20 => const Duration(seconds: 20),
      .minute => const Duration(minutes: 1),
      .paused => null,
    };
  }

  static bool get _isDesktop => switch (defaultTargetPlatform) {
    .windows || .linux || .macOS => true,
    .android || .iOS || .fuchsia => false,
  };

  void _scheduleNext(int generation) {
    if (generation != _generation || _client == null || !state.isConnected) {
      return;
    }
    _timer?.cancel();
    final cadence = _cadence();
    if (cadence == null) return;
    final updatedAt = state.updatedAt;
    final now = ref.read(clockProvider)();
    final due = updatedAt == null
        ? Duration.zero
        : cadence - now.difference(updatedAt);
    _timer = Timer(
      due.isNegative ? Duration.zero : due,
      () => unawaited(_poll(generation)),
    );
  }

  void _pollSoon(Duration delay) {
    final generation = _generation;
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(_poll(generation)));
  }

  void _onVisibility(int generation) {
    if (generation != _generation) return;
    if (!_visible) {
      unawaited(_changes?.cancel());
      _changes = null;
    }
    switch (state.phase) {
      case .connected:
        _scheduleNext(generation);
      case .connecting || .retrying when _visible && _timer?.isActive != true:
        final profile = _profile;
        if (profile != null) unawaited(_connect(generation, profile));
      case .connecting ||
          .retrying ||
          .needsPassword ||
          .unauthorized ||
          .needsSignIn ||
          .untrusted:
    }
  }

  void _listenForChanges(int generation, DownloadClient client) {
    if (_changes != null || client is! ChangeSource || !_visible) return;
    _changes = (client as ChangeSource).changes().listen(
      (_) => unawaited(_poll(generation)),
      onError: (Object error) {
        if (error is ClientFailure) _fail(generation, error);
      },
    );
  }

  void _closeClient() {
    unawaited(_changes?.cancel());
    _changes = null;
    final client = _client;
    _client = null;
    if (client != null) unawaited(client.close());
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    _polling = false;
    _pollAgain = false;
    _closeClient();
  }
}

/// Every server's state, in the user's order of the profiles.
final allSessionsProvider = Provider<List<(ServerProfile, SessionState)>>(
  (ref) => [
    for (final profile in ref.watch(profilesProvider))
      (profile, ref.watch(sessionProvider(profile.id))),
  ],
);

/// The sum of all servers' numbers, for the dashboard and the tray.
@immutable
final class const Totals({
  /// The download speed of all servers.
  final int downloadRate = 0,

  /// The upload speed of all servers.
  final int uploadRate = 0,

  /// How many servers there are.
  final int servers = 0,

  /// How many servers are connected.
  final int connected = 0,

  /// How many servers wait for their password to be typed.
  final int awaitingPassword = 0,

  /// How many items download or seed.
  final int active = 0,
}) {
  /// Creates the totals.
  this;

  /// Whether some servers are not connected, and all of those only wait for
  /// their passwords.
  bool get onlyPasswordsMissing =>
      connected < servers && connected + awaitingPassword == servers;

  @override
  bool operator ==(Object other) =>
      other is Totals &&
      other.downloadRate == downloadRate &&
      other.uploadRate == uploadRate &&
      other.servers == servers &&
      other.connected == connected &&
      other.awaitingPassword == awaitingPassword &&
      other.active == active;

  @override
  int get hashCode => Object.hash(
    downloadRate,
    uploadRate,
    servers,
    connected,
    awaitingPassword,
    active,
  );
}

/// The sum of all servers' numbers.
final totalsProvider = Provider<Totals>((ref) {
  var down = 0;
  var up = 0;
  var connected = 0;
  var awaitingPassword = 0;
  var active = 0;
  final sessions = ref.watch(allSessionsProvider);
  for (final (_, session) in sessions) {
    if (session.phase == .needsPassword) awaitingPassword++;
    if (!session.isConnected) continue;
    connected++;
    down += session.stats.downloadRate;
    up += session.stats.uploadRate;
    active += session.items.values.where(isActive).length;
  }
  return Totals(
    downloadRate: down,
    uploadRate: up,
    servers: sessions.length,
    connected: connected,
    awaitingPassword: awaitingPassword,
    active: active,
  );
});

/// Whether something happens to an item now or will by itself: it is
/// active, queued, or waits for a file host or a person.
///
/// [item] the item.
bool isUnderway(DownloadItem item) =>
    isActive(item) ||
    switch (item.state) {
      .queued || .waitingForHost || .waitingForUser => true,
      _ => false,
    };

/// Whether an item in a state runs, so that pausing it does something: it
/// is neither stopped, finished nor waiting for a start.
///
/// [state] the item's state.
bool isRunning(ItemState state) => switch (state) {
  .stopped || .finished || .collected => false,
  .downloading ||
  .seeding ||
  .queued ||
  .verifying ||
  .waitingForHost ||
  .waitingForUser ||
  .extracting ||
  .error => true,
};

/// Whether an item moves data or is busy on the server.
///
/// [item] the item.
bool isActive(DownloadItem item) => switch (item.state) {
  .downloading || .verifying || .extracting => true,
  .seeding => item.downloadRate > 0 || item.uploadRate > 0,
  .stopped ||
  .queued ||
  .collected ||
  .waitingForHost ||
  .waitingForUser ||
  .finished ||
  .error => false,
};
