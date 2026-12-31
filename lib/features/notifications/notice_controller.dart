import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/data/seen_items.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/notifications/notices.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/app_visibility.dart';
import 'package:peercat/platform/notifications/notification_service.dart';

/// Tells in notifications what happens on the servers, as the settings say:
/// the events each server tells about, the quiet hours, series grouped, and
/// one summary of what changed while Peercat did not watch.
class NoticeController {
  /// Creates the controller.
  ///
  /// [_container] the app's providers.
  /// [_notifications] the system notifications.
  /// [inFront] whether the user has Peercat in front and sees what happens;
  /// the app's lifecycle by default.
  /// [_summarize] whether what changed while Peercat did not watch comes in
  /// one summary, as for a user who returns, rather than notice by notice,
  /// as for a check in the background.
  new(
    this._container,
    this._notifications, {
    bool Function()? inFront,
    this._summarize = true,
  }) : _inFront = inFront ?? _resumed;

  final ProviderContainer _container;
  final NotificationService _notifications;
  final bool Function() _inFront;
  final bool _summarize;

  // Several servers' polls finishing close together make one batch.
  static const _batch = Duration(milliseconds: 1500);
  // At most this often, what Peercat saw is stored; hiding stores it at once.
  static const _saveEvery = Duration(seconds: 30);
  // A lost connection is told once it failed this many times in a row, so a
  // short drop stays quiet.
  static const _lostAfter = 2;
  static const _toldKept = 2000;

  final _pending = <Notice>[];
  final _summary = <Notice>[];
  // A set literal keeps the order of insertion, oldest first.
  final _told = <String>{};
  final _lost = <String>{};
  final _latest = <String, SessionState>{};
  late Map<String, SeenItems> _seen;
  Timer? _flush;
  Timer? _save;

  /// Starts following the servers.
  void start() {
    _seen = {..._container.read(seenItemsProvider).read()};
    _container
      ..listen(allSessionsProvider, _changed)
      // Android asks once, when the first server gives something to tell.
      ..listen(profilesProvider, (before, after) {
        if ((before?.isEmpty ?? true) && after.isNotEmpty) {
          unawaited(_notifications.requestPermission());
        }
      });
    final visibility = _container.read(appVisibilityProvider);
    visibility.addListener(() {
      if (!visibility.value) unawaited(save());
    });
  }

  /// Tells at once what waits for its batch and stores what Peercat has
  /// seen, as a check in the background ends; completes once the
  /// notifications are shown.
  Future<void> flush() async {
    _flush?.cancel();
    await Future.wait([_tell(), save()]);
  }

  /// Stores what Peercat has seen of each server now.
  Future<void> save() async {
    _save?.cancel();
    _save = null;
    if (_latest.isEmpty) return;
    final before = {..._seen};
    for (final MapEntry(:key, :value) in _latest.entries) {
      _seen[key] = seenOf(value);
    }
    _latest.clear();
    final profiles = {
      for (final profile in _container.read(profilesProvider)) profile.id,
    };
    _seen.removeWhere((id, _) => !profiles.contains(id));
    if (const MapEquality<String, SeenItems>().equals(before, _seen)) return;
    await _container.read(seenItemsProvider).write(_seen);
  }

  void _changed(
    List<(ServerProfile, SessionState)>? before,
    List<(ServerProfile, SessionState)> after,
  ) {
    final previous = {
      for (final (server, state)
          in before ?? const <(ServerProfile, SessionState)>[])
        server.id: state,
    };
    for (final (server, state) in after) {
      final old = previous[server.id];
      if (old == null || identical(old, state)) continue;
      _connection(server, state);
      // The first data since Peercat started tells what changed meanwhile.
      if (!old.hasData && state.hasData) {
        if (_seen[server.id] case final seen?) {
          (_summarize ? _summary : _pending).addAll(
            noticesSince(server, seen, state),
          );
        }
      }
      _pending.addAll(noticesBetween(server, old, state));
      if (state.hasData && !identical(old.items, state.items)) {
        _latest[server.id] = state;
        _save ??= Timer(_saveEvery, () => unawaited(save()));
      }
    }
    if (_pending.isNotEmpty || _summary.isNotEmpty) {
      _flush ??= Timer(_batch, () => unawaited(_tell()));
    }
  }

  void _connection(ServerProfile server, SessionState state) {
    if (state.phase == .retrying &&
        state.hasData &&
        state.attempt >= _lostAfter &&
        _lost.add(server.id)) {
      _pending.add(Notice(.connection, server));
    } else if (state.isConnected && _lost.remove(server.id)) {
      _pending.add(Notice(.connection, server, restored: true));
    }
  }

  Future<void> _tell() async {
    _flush = null;
    final settings = _container.read(settingsProvider);
    final strings = _container.read(stringsProvider);
    final quiet = settings.isQuiet(_container.read(clockProvider)());
    bool wanted(Notice notice) =>
        settings.noticesOf(notice.server.id).contains(notice.kind) &&
        (!quiet || notice.kind == .captcha) &&
        _told.add(_key(notice));
    final notices = _pending.where(wanted).toList();
    final summary = settings.summaryAfterReturn
        ? _summary.where(wanted).toList()
        : const <Notice>[];
    _pending.clear();
    _summary.clear();
    while (_told.length > _toldKept) {
      _told.remove(_told.first);
    }
    // What the user sees on the screen needs no notification.
    if (_inFront()) return;

    final shown = [if (summary.isNotEmpty) _showSummary(strings, summary)];
    final byKind = <NoticeKind, List<Notice>>{};
    for (final notice in notices) {
      (byKind[notice.kind] ??= []).add(notice);
    }
    for (final MapEntry(key: kind, value: group) in byKind.entries) {
      final series =
          settings.groupSeries &&
          group.length > 1 &&
          switch (kind) {
            .finished || .added || .error || .tracker => true,
            .captcha || .dialog || .connection => false,
          };
      if (series) {
        shown.add(_showSeries(strings, kind, group));
      } else {
        shown.addAll([for (final notice in group) _show(strings, notice)]);
      }
    }
    await Future.wait(shown);
  }

  Future<void> _show(AppLocalizations strings, Notice notice) {
    final server = notice.server.name;
    final item = notice.item?.name;
    final (title, body) = switch (notice) {
      Notice(kind: .finished) => (strings.noticeFinished, '$item · $server'),
      Notice(kind: .added) => (strings.noticeAdded, '$item · $server'),
      Notice(kind: .connection, restored: false) => (
        strings.noticeLost(server),
        strings.noticeLostBody,
      ),
      Notice(kind: .connection) => (
        strings.noticeRestored(server),
        strings.noticeRestoredBody,
      ),
      Notice(:final entry?) => (
        attentionTitle(entry, strings),
        switch (entry) {
          CaptchaEntry(:final captcha) => '${captcha.host} · $server',
          DialogEntry() || ProblemEntry() => server,
        },
      ),
      Notice() => (strings.appTitle, server),
    };
    return _notifications.show(
      id: _id(_key(notice)),
      title: title,
      body: body,
      channel: _channelOf(notice.kind),
      route: switch (notice) {
        Notice(entry: CaptchaEntry(:final captcha)) =>
          '/captcha/${captcha.id.serverId}/${captcha.id.nativeId}',
        Notice(kind: .connection) => '/server/${notice.server.id}',
        Notice(kind: .finished || .added) => '/transfers',
        Notice() => '/attention',
      },
    );
  }

  Future<void> _showSeries(
    AppLocalizations strings,
    NoticeKind kind,
    List<Notice> series,
  ) {
    final title = switch (kind) {
      .finished => strings.noticeFinishedMany(series.length),
      .added => strings.noticeAddedMany(series.length),
      .tracker => strings.noticeTrackerMany(series.length),
      .error ||
      .captcha ||
      .dialog ||
      .connection => strings.noticeErrorMany(series.length),
    };
    return _notifications.show(
      id: _id(series.map(_key).join()),
      title: title,
      body: [for (final notice in series) ?notice.item?.name].join(', '),
      channel: _channelOf(kind),
      route: kind == .finished || kind == .added ? '/transfers' : '/attention',
    );
  }

  Future<void> _showSummary(AppLocalizations strings, List<Notice> summary) {
    final byServer = <ServerProfile, List<Notice>>{};
    for (final notice in summary) {
      (byServer[notice.server] ??= []).add(notice);
    }
    String line(ServerProfile server, List<Notice> notices) {
      int count(Set<NoticeKind> kinds) =>
          notices.where((notice) => kinds.contains(notice.kind)).length;
      final finished = count({.finished});
      final failed = count({.error, .tracker});
      final added = count({.added});
      final parts = [
        if (finished > 0) strings.summaryFinished(finished),
        if (failed > 0) strings.summaryFailed(failed),
        if (added > 0) strings.summaryAdded(added),
      ];
      return '${server.name}: ${parts.join(', ')}';
    }

    final lines = [
      for (final MapEntry(key: server, value: notices) in byServer.entries)
        line(server, notices),
    ];
    return _notifications.show(
      id: _id('summary'),
      title: strings.noticeSummary,
      body: lines.join('\n'),
      channel: .summary,
      route: '/',
    );
  }

  static NotificationChannel _channelOf(NoticeKind kind) => switch (kind) {
    .finished => .finished,
    .error || .tracker => .problems,
    .captcha || .dialog => .questions,
    .connection => .connection,
    .added => .added,
  };

  static String _key(Notice notice) => [
    notice.kind.name,
    notice.server.id,
    ?notice.item?.id.nativeId,
    if (notice.entry case CaptchaEntry(:final captcha)) captcha.id.nativeId,
    if (notice.entry case DialogEntry(:final dialog)) dialog.id.nativeId,
    if (notice.kind == .connection) '${notice.restored}',
  ].join('/');

  // Notification ids are 31-bit numbers; the same event gets the same one.
  static int _id(String key) => key.hashCode & 0x7fffffff;

  static bool _resumed() =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
}
