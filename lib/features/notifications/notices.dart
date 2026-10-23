import 'package:meta/meta.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/seen_items.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/sessions/session.dart';

/// Something on a server worth a notification.
@immutable
final class Notice {
  /// Creates the notice.
  ///
  /// [kind] what happened.
  /// [server] the server it happened on.
  /// [item] the item it happened to, if any.
  /// [entry] what now waits for a person, if anything.
  /// [restored] for a connection, whether it came back rather than went.
  const new(
    this.kind,
    this.server, {
    this.item,
    this.entry,
    this.restored = false,
  });

  /// What happened.
  final NoticeKind kind;

  /// The server it happened on.
  final ServerProfile server;

  /// The item it happened to, if any.
  final DownloadItem? item;

  /// What now waits for a person, if anything.
  final AttentionEntry? entry;

  /// For a connection, whether it came back rather than went.
  final bool restored;
}

/// Whether an item has all its data, finished or seeding, also when it was
/// stopped since.
///
/// [item] the item.
bool isDone(DownloadItem item) =>
    (item.progress ?? 0) >= 1 ||
    item.state == .finished ||
    item.state == .seeding;

/// The notices for what changed on a server between two of its states.
///
/// [server] the server.
/// [before] the state before the change.
/// [after] the state after it.
List<Notice> noticesBetween(
  ServerProfile server,
  SessionState before,
  SessionState after,
) {
  // Items appear only with data; a reconnect keeps the old ones meanwhile.
  if (!before.hasData || identical(before.items, after.items)) {
    return _questions(server, before, after);
  }
  return [
    for (final item in _watched(after))
      ...switch (before.items[item.id.nativeId]) {
        null => [Notice(.added, server, item: item)],
        final known => _changes(server, known, item),
      },
    ..._questions(server, before, after),
  ];
}

/// The notices for what changed on a server since Peercat last saw it, as
/// it finds the server again after a start.
///
/// [server] the server.
/// [seen] what Peercat saw last time.
/// [now] the server's state now.
List<Notice> noticesSince(
  ServerProfile server,
  SeenItems seen,
  SessionState now,
) {
  final known = seen.all;
  return [
    for (final item in _watched(now))
      if (!known.contains(item.id.nativeId))
        Notice(.added, server, item: item)
      else ...[
        if (isDone(item) && !seen.done.contains(item.id.nativeId))
          Notice(.finished, server, item: item),
        if (problemOf(item) case final problem?
            when !seen.failed.contains(item.id.nativeId))
          _problem(server, item, problem),
      ],
  ];
}

/// What Peercat sees of a server now, to compare with later.
///
/// [state] the server's state.
SeenItems seenOf(SessionState state) {
  final done = <String>{};
  final failed = <String>{};
  final other = <String>{};
  for (final item in _watched(state)) {
    final id = item.id.nativeId;
    if (problemOf(item) != null) {
      failed.add(id);
    } else if (isDone(item)) {
      done.add(id);
    } else {
      other.add(id);
    }
  }
  return SeenItems(done: done, failed: failed, other: other);
}

// Packages waiting for a start raise nothing, as people park links in
// JDownloader's link grabber; once started they arrive as new downloads.
Iterable<DownloadItem> _watched(SessionState state) =>
    state.items.values.where((item) => item.state != .collected);

List<Notice> _changes(
  ServerProfile server,
  DownloadItem before,
  DownloadItem after,
) => [
  if (isDone(after) && !isDone(before)) Notice(.finished, server, item: after),
  if (problemOf(after) case final problem? when problemOf(before) == null)
    _problem(server, after, problem),
];

Notice _problem(ServerProfile server, DownloadItem item, Problem problem) =>
    Notice(
      problem == .tracker ? .tracker : .error,
      server,
      item: item,
      entry: ProblemEntry(server, item, problem),
    );

List<Notice> _questions(
  ServerProfile server,
  SessionState before,
  SessionState after,
) {
  final asked = {
    for (final question in before.attention)
      switch (question) {
        CaptchaRequest(:final id) || ServerDialog(:final id) => id,
      },
  };
  return [
    for (final question in after.attention)
      switch (question) {
        CaptchaRequest(:final id, item: final package)
            when !asked.contains(id) =>
          Notice(
            .captcha,
            server,
            entry: CaptchaEntry(
              server,
              question,
              package == null ? null : after.items[package.nativeId],
            ),
          ),
        ServerDialog(:final id) when !asked.contains(id) => Notice(
          .dialog,
          server,
          entry: DialogEntry(server, question),
        ),
        _ => null,
      },
  ].nonNulls.toList();
}
