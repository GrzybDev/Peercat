import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/notifications/notices.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/notifications/notification_service.dart';

/// Tells in notifications what happens on the servers, as the settings say:
/// the events each server tells about and the quiet hours.
class NoticeController {
  /// Creates the controller.
  ///
  /// [_container] the app's providers.
  /// [_notifications] the system notifications.
  /// [inFront] whether the user has Peercat in front and sees what happens;
  /// the app's lifecycle by default.
  new(this._container, this._notifications, {bool Function()? inFront})
    : _inFront = inFront ?? _resumed;

  final ProviderContainer _container;
  final NotificationService _notifications;
  final bool Function() _inFront;

  // Several servers' polls finishing close together make one batch.
  static const _batch = Duration(milliseconds: 1500);
  // A lost connection is told once it failed this many times in a row, so a
  // short drop stays quiet.
  static const _lostAfter = 2;
  static const _toldKept = 2000;

  final _pending = <Notice>[];
  // A set literal keeps the order of insertion, oldest first.
  final _told = <String>{};
  final _lost = <String>{};
  Timer? _flush;

  /// Starts following the servers.
  void start() {
    _container
      ..listen(allSessionsProvider, _changed)
      // Android asks once, when the first server gives something to tell.
      ..listen(profilesProvider, (before, after) {
        if ((before?.isEmpty ?? true) && after.isNotEmpty) {
          unawaited(_notifications.requestPermission());
        }
      });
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
      _pending.addAll(noticesBetween(server, old, state));
    }
    if (_pending.isNotEmpty) {
      _flush ??= Timer(_batch, _tell);
    }
  }

  void _connection(ServerProfile server, SessionState state) {
    if (state.phase == .retrying &&
        state.attempt >= _lostAfter &&
        _lost.add(server.id)) {
      _pending.add(Notice(.connection, server));
    } else if (state.isConnected && _lost.remove(server.id)) {
      _pending.add(Notice(.connection, server, restored: true));
    }
  }

  void _tell() {
    _flush = null;
    final settings = _container.read(settingsProvider);
    final strings = _container.read(stringsProvider);
    final quiet = settings.isQuiet(_container.read(clockProvider)());
    bool wanted(Notice notice) =>
        settings.noticesOf(notice.server.id).contains(notice.kind) &&
        (!quiet || notice.kind == .captcha) &&
        _told.add(_key(notice));
    final notices = _pending.where(wanted).toList();
    _pending.clear();
    while (_told.length > _toldKept) {
      _told.remove(_told.first);
    }
    // What the user sees on the screen needs no notification.
    if (_inFront()) return;

    for (final notice in notices) {
      _show(strings, notice);
    }
  }

  void _show(AppLocalizations strings, Notice notice) {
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
    unawaited(
      _notifications.show(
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
      ),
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
