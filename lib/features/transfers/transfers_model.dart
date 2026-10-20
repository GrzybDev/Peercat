import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;
import 'package:meta/meta.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/sessions/session.dart';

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

/// A list's items in their order, with group headings when grouped.
@immutable
final class const Listing({
  /// The rows: an [ItemId] or a [ListingGroup] heading.
  required final List<Object> rows,

  /// How many items there are in the list's scope.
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

/// The items of the list of one server, or of all servers for null, sorted
/// and grouped as the settings say.
final ProviderFamily<Listing, String?> listingProvider = Provider.family((
  ref,
  server,
) {
  final (sort, descending, grouping) = ref.watch(
    settingsProvider.select((s) => (s.sort, s.descending, s.grouping)),
  );
  final sessions = ref.watch(allSessionsProvider);
  final items = [
    for (final (profile, session) in sessions)
      if (server == null || profile.id == server) ...session.items.values,
  ];
  final shown = [...items]..sort(comparatorOf(sort, descending: descending));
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
/// a person first, then problems, then what moves, then what rests.
const List<ItemState> attentionOrder = [
  ItemState.waitingForUser,
  ItemState.error,
  ItemState.waitingForHost,
  ItemState.downloading,
  ItemState.verifying,
  ItemState.extracting,
  ItemState.seeding,
  ItemState.queued,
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
