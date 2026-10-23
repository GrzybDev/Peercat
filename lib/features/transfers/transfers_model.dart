import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;
import 'package:meta/meta.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/sessions/session.dart';

/// The groups of the state filter; an item may fall into several.
enum StateFilter {
  /// Moving data or busy on the server.
  active,

  /// Downloading.
  downloading,

  /// Seeding.
  seeding,

  /// Finished.
  finished,

  /// Stopped.
  stopped,

  /// Waiting in a queue.
  queued,

  /// Waiting for someone to start it, as in JDownloader's link grabber.
  collected,

  /// Verifying or extracting.
  verifying,

  /// Waiting for a file host or a person.
  waiting,

  /// In error.
  errors;

  /// Whether the filter is offered only while some item falls into it or it
  /// is on, as most servers never have such items.
  bool get onlyWhenUsed => this == collected;

  /// Whether [item] falls into the group.
  ///
  /// [item] the item.
  bool matches(DownloadItem item) => switch (this) {
    active => isActive(item),
    downloading => item.state == .downloading,
    seeding => item.state == .seeding,
    finished => item.state == .finished || _complete(item),
    stopped => item.state == .stopped,
    queued => item.state == .queued,
    collected => item.state == .collected,
    verifying => item.state == .verifying || item.state == .extracting,
    waiting => item.state == .waitingForHost || item.state == .waitingForUser,
    errors => item.state == .error,
  };

  // A seeding torrent counts as finished too, as its download is done.
  static bool _complete(DownloadItem item) =>
      item.state == .seeding && (item.progress ?? 0) >= 1;
}

/// What kind of items to show.
enum ItemKind {
  /// Torrents.
  torrent,

  /// Packages from file hosts.
  hosting;

  /// The kind of [item].
  ///
  /// [item] the item.
  static ItemKind of(DownloadItem item) => switch (item.extras) {
    TorrentExtras() => torrent,
    PackageExtras() => hosting,
  };
}

/// The filters of a list; values of one group widen it, groups narrow it.
@immutable
final class const TransferFilter({
  /// The states shown, all when empty.
  final Set<StateFilter> states = const {},

  /// The servers shown by profile id, all when empty.
  final Set<String> servers = const {},

  /// The kinds shown, all when empty.
  final Set<ItemKind> kinds = const {},

  /// The labels shown, matched exactly; the empty label stands for items
  /// without one.
  final Set<String> labels = const {},

  /// The trackers and file hosts shown.
  final Set<String> hosts = const {},

  /// The folders shown, as `serverId|path`.
  final Set<String> folders = const {},

  /// The text the name must contain, any case and accents.
  final String search = '',
}) {
  /// Creates the filters.
  this;

  /// How many filters are on, search not counted.
  int get count =>
      states.length +
      servers.length +
      kinds.length +
      labels.length +
      hosts.length +
      folders.length;

  /// Whether [item] passes.
  ///
  /// [item] the item.
  bool matches(DownloadItem item) {
    if (states.isNotEmpty && !states.any((state) => state.matches(item))) {
      return false;
    }
    if (servers.isNotEmpty && !servers.contains(item.id.serverId)) {
      return false;
    }
    if (kinds.isNotEmpty && !kinds.contains(ItemKind.of(item))) return false;
    if (labels.isNotEmpty) {
      final none = item.labels.isEmpty && labels.contains('');
      if (!none && !item.labels.any(labels.contains)) return false;
    }
    if (hosts.isNotEmpty && !hostsOf(item).any(hosts.contains)) return false;
    if (folders.isNotEmpty &&
        !folders.contains('${item.id.serverId}|${item.savePath}')) {
      return false;
    }
    final query = foldText(search.trim());
    return query.isEmpty || foldText(item.name).contains(query);
  }

  /// Returns the filters with the given groups replaced.
  ///
  /// [states] the states shown.
  /// [servers] the servers shown.
  /// [kinds] the kinds shown.
  /// [labels] the labels shown.
  /// [hosts] the trackers and file hosts shown.
  /// [folders] the folders shown.
  /// [search] the text the name must contain.
  TransferFilter copyWith({
    Set<StateFilter>? states,
    Set<String>? servers,
    Set<ItemKind>? kinds,
    Set<String>? labels,
    Set<String>? hosts,
    Set<String>? folders,
    String? search,
  }) => TransferFilter(
    states: states ?? this.states,
    servers: servers ?? this.servers,
    kinds: kinds ?? this.kinds,
    labels: labels ?? this.labels,
    hosts: hosts ?? this.hosts,
    folders: folders ?? this.folders,
    search: search ?? this.search,
  );

  @override
  bool operator ==(Object other) =>
      other is TransferFilter &&
      const SetEquality<StateFilter>().equals(other.states, states) &&
      const SetEquality<String>().equals(other.servers, servers) &&
      const SetEquality<ItemKind>().equals(other.kinds, kinds) &&
      const SetEquality<String>().equals(other.labels, labels) &&
      const SetEquality<String>().equals(other.hosts, hosts) &&
      const SetEquality<String>().equals(other.folders, folders) &&
      other.search == search;

  @override
  int get hashCode => Object.hash(count, search);
}

/// The trackers or file hosts of an item.
///
/// [item] the item.
Iterable<String> hostsOf(DownloadItem item) => switch (item.extras) {
  TorrentExtras(:final trackerHost?) => [trackerHost],
  TorrentExtras() => const [],
  PackageExtras(:final hosts) => hosts,
};

/// Lowercases a text and drops Polish diacritics, so "zrodla" finds
/// "źródła".
///
/// [text] the text.
String foldText(String text) {
  const from = 'ąćęłńóśźż';
  const to = 'acelnoszz';
  final lower = text.toLowerCase();
  final buffer = StringBuffer();
  for (final char in lower.split('')) {
    final index = from.indexOf(char);
    buffer.write(index < 0 ? char : to[index]);
  }
  return buffer.toString();
}

/// The filters of the transfer lists.
final transferFilterProvider =
    NotifierProvider<TransferFilterNotifier, TransferFilter>(
      TransferFilterNotifier.new,
    );

/// Changes the filters of the transfer lists.
class TransferFilterNotifier extends Notifier<TransferFilter> {
  @override
  TransferFilter build() => const TransferFilter();

  /// Turns a state filter on or off.
  ///
  /// [value] the state.
  void toggleState(StateFilter value) =>
      state = state.copyWith(states: _toggled(state.states, value));

  /// Turns a server filter on or off.
  ///
  /// [id] the server profile's id.
  void toggleServer(String id) =>
      state = state.copyWith(servers: _toggled(state.servers, id));

  /// Turns a kind filter on or off.
  ///
  /// [kind] the kind.
  void toggleKind(ItemKind kind) =>
      state = state.copyWith(kinds: _toggled(state.kinds, kind));

  /// Turns a label filter on or off.
  ///
  /// [label] the label, empty for items without one.
  void toggleLabel(String label) =>
      state = state.copyWith(labels: _toggled(state.labels, label));

  /// Turns a tracker or host filter on or off.
  ///
  /// [host] the host.
  void toggleHost(String host) =>
      state = state.copyWith(hosts: _toggled(state.hosts, host));

  /// Turns a folder filter on or off.
  ///
  /// [folder] the folder as `serverId|path`.
  void toggleFolder(String folder) =>
      state = state.copyWith(folders: _toggled(state.folders, folder));

  /// Sets the searched text.
  ///
  /// [text] the text.
  void search(String text) => state = state.copyWith(search: text);

  /// Turns every filter off, keeping the search.
  void clear() => state = TransferFilter(search: state.search);

  static Set<T> _toggled<T>(Set<T> values, T value) => values.contains(value)
      ? ({...values}..remove(value))
      : {...values, value};
}

/// A list's items in their order, with group headings when grouped.
@immutable
final class const Listing({
  /// The rows: an [ItemId] or a [ListingGroup] heading.
  required final List<Object> rows,

  /// How many items there are in the list's scope before filtering.
  required final int total,
}) {
  /// Creates the listing.
  this;

  /// The items, without headings.
  Iterable<ItemId> get ids => rows.whereType<ItemId>();

  @override
  bool operator ==(Object other) =>
      other is Listing &&
      other.total == total &&
      const ListEquality<Object>().equals(other.rows, rows);

  @override
  int get hashCode => Object.hash(total, rows.length);
}

/// A heading of a grouped list.
@immutable
final class const ListingGroup({
  /// The server's id, when grouped by server.
  final String? server,

  /// The label, when grouped by label; empty for items without one.
  final String? label,

  /// How many items the group holds.
  final int count = 0,
}) {
  /// Creates the heading.
  this;

  @override
  bool operator ==(Object other) =>
      other is ListingGroup &&
      other.server == server &&
      other.label == label &&
      other.count == count;

  @override
  int get hashCode => Object.hash(server, label, count);
}

/// The items of the list of one server, or of all servers for null, after
/// the filters, sorted and grouped as the settings say.
final ProviderFamily<Listing, String?> listingProvider = Provider.family((
  ref,
  server,
) {
  final filter = ref.watch(transferFilterProvider);
  final (sort, descending, grouping) = ref.watch(
    settingsProvider.select((s) => (s.sort, s.descending, s.grouping)),
  );
  final sessions = ref.watch(allSessionsProvider);
  final starting = ref.watch(startingProvider);
  final items = [
    for (final (profile, session) in sessions)
      if (server == null || profile.id == server) ...[
        ...session.items.values,
        // A started package keeps its place until its row folds away.
        for (final MapEntry(key: id, value: start) in starting.entries)
          if (id.serverId == profile.id &&
              !session.items.containsKey(id.nativeId))
            start.item,
      ],
  ];
  final shown = items.where(filter.matches).toList()
    ..sort(comparatorOf(sort, descending: descending));
  final rows = <Object>[];
  switch (grouping) {
    case .none:
      rows.addAll(shown.map((item) => item.id));
    case .server:
      for (final (profile, _) in sessions) {
        final group = shown.where((i) => i.id.serverId == profile.id).toList();
        if (group.isEmpty) continue;
        rows
          ..add(ListingGroup(server: profile.id, count: group.length))
          ..addAll(group.map((item) => item.id));
      }
    case .label:
      final labels = {for (final item in shown) ...item.labels}.toList()
        ..sort();
      for (final label in [...labels, '']) {
        final group = shown
            .where(
              (i) =>
                  label.isEmpty ? i.labels.isEmpty : i.labels.contains(label),
            )
            .toList();
        if (group.isEmpty) continue;
        rows
          ..add(ListingGroup(label: label, count: group.length))
          ..addAll(group.map((item) => item.id));
      }
  }
  return Listing(rows: rows, total: items.length);
});

/// The order of states when the list is sorted by what needs attention:
/// a person first, then problems, then what moves, then what waits for a
/// start, then what rests.
const List<ItemState> attentionOrder = [
  ItemState.waitingForUser,
  ItemState.error,
  ItemState.waitingForHost,
  ItemState.downloading,
  ItemState.verifying,
  ItemState.extracting,
  ItemState.seeding,
  ItemState.queued,
  ItemState.collected,
  ItemState.stopped,
  ItemState.finished,
];

/// Compares items by a sort key.
///
/// [key] what to sort by.
/// [descending] whether the largest or most urgent comes first.
Comparator<DownloadItem> comparatorOf(SortKey key, {required bool descending}) {
  int byName(DownloadItem a, DownloadItem b) =>
      foldText(a.name).compareTo(foldText(b.name));
  final direction = descending ? -1 : 1;
  int numbers(num? a, num? b) => (a ?? -1).compareTo(b ?? -1) * direction;
  return (a, b) {
    final order = switch (key) {
      .attention => (_urgency(a) - _urgency(b)) * (descending ? 1 : -1),
      .name => byName(a, b) * (descending ? -1 : 1),
      .progress => numbers(a.progress, b.progress),
      .downloadSpeed => numbers(a.downloadRate, b.downloadRate),
      .uploadSpeed => numbers(a.uploadRate, b.uploadRate),
      .eta => numbers(a.eta?.inSeconds ?? 1 << 40, b.eta?.inSeconds ?? 1 << 40),
      .ratio => numbers(_ratio(a), _ratio(b)),
      .size => numbers(a.sizeBytes, b.sizeBytes),
      .added => numbers(
        a.addedAt?.millisecondsSinceEpoch,
        b.addedAt?.millisecondsSinceEpoch,
      ),
      .queue => (_queue(a) - _queue(b)) * (descending ? -1 : 1),
    };
    return order != 0 ? order : byName(a, b);
  };
}

int _urgency(DownloadItem item) {
  final problem = problemOf(item);
  // Missing files come after other errors, as nothing on the server broke.
  if (problem == .offline) return attentionOrder.indexOf(.error) + 1;
  return attentionOrder.indexOf(item.state) * 2;
}

double? _ratio(DownloadItem item) => switch (item.extras) {
  TorrentExtras(:final ratio) => ratio,
  PackageExtras() => null,
};

// Finished items sort after every queued one.
int _queue(DownloadItem item) => switch (item.extras) {
  TorrentExtras(:final queuePosition) =>
    queuePosition + ((item.progress ?? 0) >= 1 ? 1000000 : 0),
  PackageExtras() => 2000000,
};

/// The items chosen for a bulk action.
final selectionProvider = NotifierProvider<SelectionNotifier, Set<ItemId>>(
  SelectionNotifier.new,
);

/// Chooses items for bulk actions.
class SelectionNotifier extends Notifier<Set<ItemId>> {
  @override
  Set<ItemId> build() {
    // Items that leave their list leave the selection, as a started package
    // of JDownloader's link grabber comes back under a new id.
    ref.listen(allSessionsProvider, (_, sessions) {
      if (state.isEmpty) return;
      final known = _idsOf(sessions);
      if (!state.every(known.contains)) {
        state = state.where(known.contains).toSet();
      }
    });
    return const {};
  }

  /// Adds or removes an item.
  ///
  /// [id] the item.
  void toggle(ItemId id) =>
      state = state.contains(id) ? ({...state}..remove(id)) : {...state, id};

  /// Chooses the given items.
  ///
  /// [ids] the items.
  void set(Iterable<ItemId> ids) => state = {...ids};

  /// Ends the selection.
  void clear() => state = const {};
}

/// Items leaving the list after a countdown with undo, by when their removal
/// is sent; they stay until the server confirms.
final pendingRemovalsProvider =
    NotifierProvider<PendingRemovalsNotifier, Map<ItemId, DateTime>>(
      PendingRemovalsNotifier.new,
    );

/// Counts down removals from the list and sends them unless undone.
class PendingRemovalsNotifier extends Notifier<Map<ItemId, DateTime>> {
  final _timers = <ItemId, Timer>{};

  @override
  Map<ItemId, DateTime> build() {
    ref
      ..onDispose(() {
        for (final timer in _timers.values) {
          timer.cancel();
        }
      })
      // A removal is over once the server's list no longer has the item.
      ..listen(allSessionsProvider, (_, sessions) {
        if (state.isEmpty) return;
        final known = _idsOf(sessions);
        final gone = [
          for (final id in state.keys)
            if (!known.contains(id) && !(_timers[id]?.isActive ?? false)) id,
        ];
        if (gone.isNotEmpty) undo(gone);
      });
    return const {};
  }

  /// Starts the countdown for items; their data stays on the server.
  ///
  /// [ids] the items.
  void remove(List<ItemId> ids) {
    final at = ref.read(clockProvider)().add(Motion.removalCountdown);
    state = {...state, for (final id in ids) id: at};
    for (final (server, group) in _byServer(ids)) {
      final timer = Timer(Motion.removalCountdown, () async {
        try {
          await ref
              .read(sessionProvider(server).notifier)
              .execute(RemoveItems(group, deleteData: false));
        } on Object {
          // The rows come back as they were when the server refuses.
          undo(group);
        }
      });
      for (final id in group) {
        _timers[id] = timer;
      }
    }
  }

  /// Cancels the countdown for items.
  ///
  /// [ids] the items.
  void undo(Iterable<ItemId> ids) {
    for (final id in ids) {
      _timers.remove(id)?.cancel();
    }
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (!ids.contains(key)) key: value,
    };
  }

  static Iterable<(String, List<ItemId>)> _byServer(List<ItemId> ids) =>
      groupBy(ids, (id) => id.serverId).entries.map((e) => (e.key, e.value));
}

Set<ItemId> _idsOf(List<(ServerProfile, SessionState)> sessions) => {
  for (final (_, session) in sessions)
    for (final item in session.items.values) item.id,
};

/// Whether starting an item has nothing to move: it waits for a start and
/// the file of each of its links is gone.
///
/// [item] the item.
bool hasNothingToStart(DownloadItem item) =>
    item.state == .collected &&
    switch (item.extras) {
      PackageExtras(:final links) => links.every(
        (link) => link.availability == .offline,
      ),
      TorrentExtras() => false,
    };

/// A package waiting for a start that was just started, shown as moving
/// until its server's list tells where its links went.
@immutable
final class const Starting({
  /// The package as it was when it was started, which its row shows once
  /// it left the list.
  required final DownloadItem item,

  /// Whether the move showed while the package was gone from the list, so
  /// that its row folds away.
  final bool leaving = false,
}) {
  /// Creates the entry.
  this;
}

/// Packages waiting for a start that were just started, by their ids.
final startingProvider =
    NotifierProvider<StartingNotifier, Map<ItemId, Starting>>(
      StartingNotifier.new,
    );

/// Keeps started packages in their rows as moving until a download package
/// with one of their links arrives or what stays behind shows, so that the
/// rows do not flicker while the links are in neither list.
class StartingNotifier extends Notifier<Map<ItemId, Starting>> {
  // A move the list never shows is forgotten after this.
  static const _limit = Duration(seconds: 30);
  final _timers = <ItemId, Timer>{};

  @override
  Map<ItemId, Starting> build() {
    ref
      ..onDispose(() {
        for (final timer in _timers.values) {
          timer.cancel();
        }
      })
      ..listen(allSessionsProvider, (_, sessions) {
        if (state.isEmpty) return;
        final items = {
          for (final (_, session) in sessions)
            for (final item in session.items.values) item.id: item,
        };
        // Finishing replaces the map, so the loop goes on over the old one.
        for (final MapEntry(key: id, value: start) in state.entries) {
          if (!start.leaving &&
              (_leftBehind(items[id], start.item) ||
                  _arrived(start.item, items.values))) {
            _finish(id);
          }
        }
      });
    return const {};
  }

  /// Shows packages as moving.
  ///
  /// [items] the packages.
  void start(Iterable<DownloadItem> items) {
    if (items.isEmpty) return;
    state = {...state, for (final item in items) item.id: Starting(item: item)};
    for (final item in items) {
      _timers.remove(item.id)?.cancel();
      _timers[item.id] = Timer(_limit, () => _finish(item.id));
    }
  }

  /// Shows packages as they are again, as when their start failed.
  ///
  /// [ids] the packages.
  void end(Iterable<ItemId> ids) {
    if (ids.isEmpty) return;
    for (final id in ids) {
      _timers.remove(id)?.cancel();
    }
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (!ids.contains(key)) key: value,
    };
  }

  // A row whose package is gone from the list folds away before it goes.
  void _finish(ItemId id) {
    final start = state[id];
    if (start == null) return;
    final gone = !ref
        .read(sessionProvider(id.serverId))
        .items
        .containsKey(id.nativeId);
    if (!gone) return end([id]);
    _timers.remove(id)?.cancel();
    _timers[id] = Timer(Motion.rowCollapse, () => end([id]));
    state = {...state, id: Starting(item: start.item, leaving: true)};
  }

  static List<HosterLink> _linksOf(DownloadItem item) => switch (item.extras) {
    PackageExtras(:final links) => links,
    TorrentExtras() => const [],
  };

  // The package is back with fewer links: those that stay behind.
  static bool _leftBehind(DownloadItem? item, DownloadItem started) =>
      item != null &&
      !const ListEquality<ItemId>().equals(
        [for (final link in _linksOf(item)) link.id],
        [for (final link in _linksOf(started)) link.id],
      );

  // Another package holds one of its links: the one they moved to.
  static bool _arrived(DownloadItem started, Iterable<DownloadItem> items) {
    final links = {
      for (final link in _linksOf(started)) link.startedId ?? link.id,
    };
    return items.any(
      (item) =>
          item.id != started.id &&
          _linksOf(item).any((link) => links.contains(link.id)),
    );
  }
}

/// The items that came into their server's list with its latest poll; a
/// server's first data brings none.
final arrivalsProvider = NotifierProvider<ArrivalsNotifier, Set<ItemId>>(
  ArrivalsNotifier.new,
);

/// Notes which items each poll brings, so that their rows can show where
/// they went in the list.
class ArrivalsNotifier extends Notifier<Set<ItemId>> {
  @override
  Set<ItemId> build() {
    ref.listen(allSessionsProvider, (previous, sessions) {
      final before = <String, SessionState>{
        for (final (profile, session) in [...?previous]) profile.id: session,
      };
      final arrived = {
        for (final (profile, session) in sessions)
          if (before[profile.id] case final old?
              when old.hasData && !identical(old.items, session.items))
            for (final item in session.items.values)
              if (!old.items.containsKey(item.id.nativeId)) item.id,
      };
      if (arrived.isNotEmpty || state.isNotEmpty) state = arrived;
    });
    return const {};
  }
}

/// The active items of one server, or of all for null, in the order of
/// what needs attention, for the dashboard and the tray.
final ProviderFamily<Listing, String?> activeItemsProvider = Provider.family((
  ref,
  server,
) {
  final items = [
    for (final (profile, session) in ref.watch(allSessionsProvider))
      if (server == null || profile.id == server)
        ...session.items.values.where(isActive),
  ]..sort(comparatorOf(.attention, descending: true));
  return Listing(
    rows: [for (final item in items) item.id],
    total: items.length,
  );
});
