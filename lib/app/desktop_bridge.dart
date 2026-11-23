import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/app.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/attention/attention.dart';
import 'package:peercat/features/sessions/session.dart';
import 'package:peercat/features/settings/settings_sections.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';

/// Ties the app to its desktop window: closing goes the way the settings
/// say, asking on the first close, the compact tray window shows its own
/// page, and the taskbar button shows how far the downloads are and how much
/// needs attention.
class DesktopBridge extends ConsumerStatefulWidget {
  /// Creates the bridge.
  ///
  /// [desktop] the window, tray and taskbar.
  /// [child] the app below.
  const new({required this.desktop, required this.child, super.key});

  /// The window, tray and taskbar.
  final DesktopServices desktop;

  /// The app below.
  final Widget child;

  @override
  ConsumerState<DesktopBridge> createState() => _DesktopBridgeState();
}

class _DesktopBridgeState extends ConsumerState<DesktopBridge> {
  int? _shownProgress;
  String? _beforeCompact;
  bool _switching = false;

  @override
  void initState() {
    super.initState();
    widget.desktop.window
      ..onCloseRequested = _close
      ..mode.addListener(_modeChanged);
    ref
      ..listenManual(
        allSessionsProvider,
        (_, sessions) => _showProgress(sessions),
        fireImmediately: true,
      )
      ..listenManual(
        attentionProvider.select((entries) => entries.length),
        (_, count) => widget.desktop.taskbar.setBadge(count),
        fireImmediately: true,
      );
  }

  @override
  void dispose() {
    widget.desktop.window
      ..onCloseRequested = null
      ..mode.removeListener(_modeChanged);
    super.dispose();
  }

  // The compact window is a page of its own; the full window comes back to
  // where it was. The window switches pages at once: with animations paused
  // for that frame, the new page comes without a transition.
  void _modeChanged() {
    final router = ref.read(routerProvider);
    final location = router.routerDelegate.currentConfiguration.uri;
    if (widget.desktop.window.mode.value == .compact) {
      if (location.path != '/tray') _beforeCompact = location.toString();
      router.go('/tray');
    } else if (location.path == '/tray') {
      router.go(_beforeCompact ?? '/');
    }
    setState(() => _switching = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _switching = false);
    });
  }

  // Without a tray a hidden window could never come back.
  void _close() => switch (ref.read(settingsProvider).closeAction) {
    _ when !widget.desktop.trayAvailable => widget.desktop.quit(),
    .minimize => widget.desktop.window.hideToTray(),
    .quit => widget.desktop.quit(),
    .ask => unawaited(_ask()),
  };

  Future<void> _ask() async {
    final context = ref
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentContext;
    if (context == null || !context.mounted) return;
    final answer = await showDialog<(CloseAction, bool)>(
      context: context,
      builder: (_) => const _CloseDialog(),
    );
    if (answer == null) return;
    final (action, remember) = answer;
    if (remember) {
      ref
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(closeAction: action));
    }
    action == .quit
        ? widget.desktop.quit()
        : widget.desktop.window.hideToTray();
  }

  // Only whole percents reach the taskbar, so a poll that changes nothing
  // visible sends nothing.
  void _showProgress(List<(ServerProfile, SessionState)> sessions) {
    var done = 0;
    var size = 0;
    for (final (_, session) in sessions) {
      for (final item in session.items.values) {
        if (item.state != ItemState.downloading) continue;
        done += item.doneBytes ?? 0;
        size += item.sizeBytes ?? 0;
      }
    }
    final percent = size == 0 ? null : done * 100 ~/ size;
    if (percent == _shownProgress) return;
    _shownProgress = percent;
    widget.desktop.taskbar.setProgress(percent == null ? null : percent / 100);
  }

  @override
  Widget build(BuildContext context) =>
      TickerMode(enabled: !_switching, child: widget.child);
}

class _CloseDialog extends StatefulWidget {
  const new();

  @override
  State<_CloseDialog> createState() => _CloseDialogState();
}

class _CloseDialogState extends State<_CloseDialog> {
  CloseAction _action = .minimize;
  bool _remember = true;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(strings.closeTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 14,
          children: [
            Text(strings.closeBody),
            CloseChoice(
              selected: _action,
              ask: false,
              onSelected: (action) => setState(() => _action = action),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(strings.rememberChoice),
              subtitle: Text(strings.rememberChoiceHint),
              value: _remember,
              onChanged: (value) => setState(() => _remember = value),
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.cancel),
        ),
        FilledButton(
          autofocus: true,
          onPressed: () => Navigator.pop(context, (_action, _remember)),
          child: Text(
            _action == .quit
                ? strings.closeQuitShort
                : strings.closeMinimizeShort,
          ),
        ),
      ],
    );
  }
}
