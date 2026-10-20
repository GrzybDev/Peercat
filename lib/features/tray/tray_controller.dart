import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/intake/intake_provider.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/stats/limits_sheet.dart';
import 'package:peercat/features/tray/tray_icon_art.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/tray_menu.dart';
import 'package:peercat/platform/desktop/tray_service.dart';
import 'package:peercat/platform/desktop/window_service.dart';
import 'package:win32/win32.dart' show GetSystemMetrics, SM_CXSMICON;

/// Draws the tray icon as a PNG image.
///
/// [attention] how many things need attention.
/// [dark] whether the taskbar is dark.
typedef TrayIconDrawer = Future<Uint8List> Function({
  required int attention,
  required bool dark,
});

/// Keeps the tray icon, its tooltip and its menu in step with the servers,
/// and carries out what the menu offers.
class TrayController {
  /// Creates the controller.
  ///
  /// [_container] the app's providers.
  /// [_tray] the tray icon.
  /// [_window] the main window.
  /// [_darkTaskbar] whether the taskbar is dark.
  /// [_quit] ends the app.
  /// [draw] draws the icon; the cat with its badge by default.
  /// [_compact] whether a click opens the compact window.
  new(
    this._container, {
    required this._tray,
    required this._window,
    required this._darkTaskbar,
    required this._quit,
    TrayIconDrawer? draw,
    this._compact = true,
  }) : _draw = draw ?? _drawIcon;

  final ProviderContainer _container;
  final TrayService _tray;
  final WindowService _window;
  final ValueListenable<bool> _darkTaskbar;
  final VoidCallback _quit;
  final TrayIconDrawer _draw;
  final bool _compact;

  static const _limits = [1, 2, 5, 10, 20, 50];
  static const _megabyte = 1000000;
  // How many waiting things the menu names before the entry for all.
  static const _attentionShown = 8;

  (int, bool)? _drawn;
  int _drawing = 0;
  bool _pending = false;

  /// Shows the tray icon and follows the servers from then on.
  Future<void> start() async {
    final attention = _container.read(attentionProvider).length;
    final dark = _darkTaskbar.value;
    _drawn = (attention, dark);
    _tray.start(
      icon: await _draw(attention: attention, dark: dark),
      tooltip: tooltip(),
      entries: menu,
      onClick: _click,
      onDoubleClick: _window.show,
    );
    _container
      ..listen(allSessionsProvider, (_, _) => _changed())
      ..listen(stringsProvider, (_, _) => _changed())
      ..listen(
        settingsProvider.select((s) => s.tooltipSpeeds),
        (_, _) => _changed(),
      )
      ..listen(
        settingsProvider.select((s) => s.trayAlways),
        (_, _) => _showIcon(),
        fireImmediately: true,
      );
    _darkTaskbar.addListener(_changed);
    _window.visible.addListener(_showIcon);
  }

  // Linux trays tell no place for the compact window to open at.
  void _click() {
    final place = _compact ? _tray.place() : null;
    if (place == null ||
        (_window.visible.value && _window.mode.value == .full)) {
      unawaited(_window.show());
    } else if (_window.visible.value) {
      _window.hideToTray();
    } else if (!_window.justHidCompact) {
      unawaited(
        _window.showCompact(anchor: place.icon, workArea: place.workArea),
      );
    }
  }

  void _showIcon() => _tray.setVisible(
    visible:
        _container.read(settingsProvider).trayAlways || !_window.visible.value,
  );

  void _changed() {
    if (_pending) return;
    _pending = true;
    // A listener runs while the providers update; values derived from the
    // sessions, such as the attention, are current only once that is done.
    scheduleMicrotask(() {
      _pending = false;
      _tray
        ..setTooltip(tooltip())
        ..menuChanged();
      unawaited(_redraw());
    });
  }

  /// The text shown when hovering over the icon: speeds, what is active and
  /// waits, and how many servers answer.
  String tooltip() {
    final strings = _container.read(stringsProvider);
    final totals = _container.read(totalsProvider);
    final attention = _container.read(attentionProvider).length;
    if (totals.servers == 0) {
      return '${strings.appTitle}\n${strings.noServersYet}';
    }
    final formats = Formats(strings.localeName, strings);
    final down = formats.speed(totals.downloadRate);
    final up = formats.speed(totals.uploadRate);
    return [
      strings.appTitle,
      if (_container.read(settingsProvider).tooltipSpeeds) '↓ $down · ↑ $up',
      [
        strings.activeCount(totals.active),
        if (attention > 0) strings.attentionWaiting(attention),
      ].join(' · '),
      strings.serversConnected(totals.connected, totals.servers),
    ].join('\n');
  }

  /// The menu's entries for the servers as they are now.
  List<TrayEntry> menu() {
    final strings = _container.read(stringsProvider);
    final sessions = [
      for (final (profile, session) in _container.read(allSessionsProvider))
        if (session.isConnected) (profile, session),
    ];
    final attention = _container.read(attentionProvider);
    return [
      TrayItem(strings.trayOpen, () => unawaited(_window.show())),
      TrayItem(strings.trayAddClipboard, () => unawaited(_addFromClipboard())),
      TrayItem(strings.trayAddFile, () => unawaited(_addFiles())),
      if (attention.isNotEmpty) ...[
        const TraySeparator(),
        TraySubmenu(strings.trayAttention(attention.length), [
          for (final entry in attention.take(_attentionShown))
            TrayItem(
              '${attentionTitle(entry, strings)} · ${entry.server.name}',
              () => unawaited(_open(_routeOf(entry))),
            ),
          if (attention.length > _attentionShown) ...[
            const TraySeparator(),
            TrayItem(strings.seeAll, () => unawaited(_open('/attention'))),
          ],
        ]),
      ],
      if (sessions.isNotEmpty) ...[
        const TraySeparator(),
        ..._controls(strings, sessions),
        if (sessions.length > 1)
          TraySubmenu(strings.navServers, [
            for (final session in sessions)
              TraySubmenu(session.$1.name, _controls(strings, [session])),
          ]),
      ],
      const TraySeparator(),
      TrayItem(strings.navSettings, () => unawaited(_open('/settings'))),
      TrayItem(strings.trayQuit, _quit),
    ];
  }

  // Starting, pausing, limits and the slow mode of some servers.
  List<TrayEntry> _controls(
    AppLocalizations strings,
    List<(ServerProfile, SessionState)> sessions,
  ) {
    List<(ServerProfile, SessionState)> those(Capability capability) => [
      for (final entry in sessions)
        if (entry.$2.info!.capabilities.contains(capability)) entry,
    ];
    final startStop = those(.globalStartStop);
    final limited = those(.globalSpeedLimits);
    // The servers with a slow mode are the torrent ones, the only ones that
    // upload.
    final slow = those(.alternativeSpeed);
    final slowOn = slow.where((s) => s.$2.stats.alternativeSpeed ?? false);
    return [
      if (startStop.isNotEmpty) ...[
        TrayItem(
          strings.trayResumeAll,
          () => _each(startStop, (_) => const ControlDownloads(.start)),
        ),
        TrayItem(
          strings.trayPauseAll,
          () => _each(startStop, (_) => const ControlDownloads(.stop)),
        ),
      ],
      if (limited.isNotEmpty)
        _limitMenu(
          strings,
          strings.trayDownloadLimit,
          limited,
          (stats) => stats.normalDownloadLimit,
          (stats, limit) => SetGlobalSpeedLimits(
            downloadBytesPerSecond: limit,
            uploadBytesPerSecond: stats.normalUploadLimit,
          ),
        ),
      if (slow.isNotEmpty)
        _limitMenu(
          strings,
          strings.trayUploadLimit,
          slow,
          (stats) => stats.normalUploadLimit,
          (stats, limit) => SetGlobalSpeedLimits(
            downloadBytesPerSecond: stats.normalDownloadLimit,
            uploadBytesPerSecond: limit,
          ),
        ),
      if (slow.isNotEmpty)
        TrayItem(
          // Windows menus draw no mixed check mark, so the label tells it.
          slowOn.isEmpty || slowOn.length == slow.length
              ? strings.turtleMode
              : '${strings.turtleMode} '
                    '(${strings.activeOf(slowOn.length, slow.length)})',
          () => _each(
            slow,
            (_) => SetAlternativeSpeed(enabled: slowOn.length < slow.length),
          ),
          check: slowOn.isEmpty
              ? .none
              : slowOn.length == slow.length
              ? .checked
              : .mixed,
        ),
    ];
  }

  TraySubmenu _limitMenu(
    AppLocalizations strings,
    String title,
    List<(ServerProfile, SessionState)> sessions,
    int? Function(ServerStats stats) current,
    ClientCommand Function(ServerStats stats, int? limit) command,
  ) {
    final values = {
      for (final (_, session) in sessions) current(session.stats),
    };
    final shared = values.length == 1 ? values.single : -1;
    TrayItem choice(String label, int? limit) => TrayItem(
      label,
      () => _each(sessions, (stats) => command(stats, limit)),
      check: shared == limit ? .checked : .none,
    );
    return TraySubmenu(title, [
      choice(strings.noLimit, null),
      for (final limit in _limits)
        choice('$limit ${strings.megabytesPerSecond}', limit * _megabyte),
      const TraySeparator(),
      TrayItem(strings.customLimit, () => unawaited(_customLimits(sessions))),
    ]);
  }

  void _each(
    List<(ServerProfile, SessionState)> sessions,
    ClientCommand Function(ServerStats stats) command,
  ) {
    for (final (profile, session) in sessions) {
      unawaited(
        _container
            .read(sessionProvider(profile.id).notifier)
            .execute(command(session.stats))
            // A server that refuses shows it in its own state.
            .catchError((Object _) {}),
      );
    }
  }

  static String _routeOf(AttentionEntry entry) => switch (entry) {
    CaptchaEntry(:final captcha) =>
      '/captcha/${captcha.id.serverId}/${captcha.id.nativeId}',
    DialogEntry() || ProblemEntry() => '/attention',
  };

  Future<void> _open(String route) async {
    await _window.show();
    unawaited(_container.read(routerProvider).push(route));
  }

  Future<void> _customLimits(
    List<(ServerProfile, SessionState)> sessions,
  ) async {
    await _window.show();
    final context = _container
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentContext;
    if (context == null || !context.mounted) return;
    await showLimitsSheet(
      context,
      serverId: sessions.length == 1 ? sessions.single.$1.id : null,
    );
  }

  Future<void> _addFromClipboard() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    await _window.show();
    unawaited(
      _container
          .read(routerProvider)
          .push('/add', extra: text?.trim().isEmpty ?? true ? null : text),
    );
  }

  Future<void> _addFiles() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: [
        'torrent',
        for (final type in ContainerType.values) type.name,
      ],
    );
    final paths = [for (final file in files) ?file.path];
    if (paths.isEmpty) return;
    await _window.show();
    _container.read(intakeProvider.notifier).addAll(IntakeItem.parseAll(paths));
  }

  Future<void> _redraw() async {
    final attention = _container.read(attentionProvider).length;
    final dark = _darkTaskbar.value;
    if (_drawn == (attention, dark)) return;
    _drawn = (attention, dark);
    // A newer drawing replaces one still on its way.
    final drawing = ++_drawing;
    final png = await _draw(attention: attention, dark: dark);
    if (drawing == _drawing) _tray.setIcon(png);
  }

  static Future<Uint8List> _drawIcon({
    required int attention,
    required bool dark,
  }) => drawTrayIcon(
    // Windows draws tray icons at the small icon size of the display's
    // scale; other trays scale a large icon down.
    size: Platform.isWindows ? GetSystemMetrics(SM_CXSMICON) : 64,
    dark: dark,
    attention: attention,
    // Linux panels are light or dark, and the tray does not say which.
    brand: Platform.isLinux,
  );
}
