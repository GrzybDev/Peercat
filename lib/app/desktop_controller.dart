import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/app/providers.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/tray/tray_controller.dart';
import 'package:peercat/platform/desktop/autostart_service.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';
import 'package:peercat/platform/desktop/process_hints.dart';

/// Starting with the system, or null where the system offers none or on a
/// phone.
final autostartProvider = Provider<AutostartService?>(
  (ref) => ref.watch(desktopServicesProvider) == null
      ? null
      : AutostartService.create(hidden: ref.read(settingsProvider).startHidden),
);

/// Whether the key combination that shows the window is Peercat's; another
/// program may hold it.
final showShortcutHeldProvider = NotifierProvider<_Held, bool>(_Held.new);

class _Held extends Notifier<bool> {
  @override
  bool build() => true;

  bool get held => state;

  set held(bool value) => state = value;
}

/// Keeps the desktop integrations in step with the settings: the tray, the
/// key combination that shows the window, starting with the system, the
/// links and files the system hands to Peercat, and how much the hidden app
/// matters to Windows.
class DesktopController {
  /// Creates the controller.
  ///
  /// [_container] the app's providers.
  /// [_desktop] the window, tray and taskbar.
  new(this._container, this._desktop);

  final ProviderContainer _container;
  final DesktopServices _desktop;

  /// Shows the tray icon and follows the settings from then on.
  Future<void> start() async {
    _container
      ..listen(
        settingsProvider.select((s) => s.showShortcut),
        (_, accelerator) =>
            _container.read(showShortcutHeldProvider.notifier).held = _desktop
                .shortcut
                .set(accelerator, _desktop.window.toggle),
        fireImmediately: true,
      )
      ..listen(
        settingsProvider.select((s) => s.startHidden),
        (_, hidden) =>
            _container.read(autostartProvider)?.setHidden(hidden: hidden),
        // An AppImage may have moved since its entry was written.
        fireImmediately: Platform.isLinux,
      );
    if (Platform.isWindows) {
      void hint() => ProcessHints.apply(hidden: !_desktop.window.visible.value);
      _desktop.window.visible.addListener(hint);
      hint();
    }
    // A development build would point the system at its build folder.
    if (kReleaseMode) {
      _container.listen(
        settingsProvider.select((s) => s.disabledIntake),
        (_, disabled) => _registerKinds(disabled),
        fireImmediately: true,
      );
    }
    if (_desktop.trayHost case final host?) {
      unawaited(host.start(onWatcher: _desktop.tray.recreate));
      // Without a tray a window started hidden could never be opened.
      Timer(const Duration(seconds: 10), () {
        if (!_desktop.trayAvailable && !_desktop.window.shownOnce.value) {
          unawaited(_desktop.window.show());
        }
      });
    }
    await TrayController(
      _container,
      tray: _desktop.tray,
      window: _desktop.window,
      darkTaskbar: _desktop.system.darkTaskbar,
      quit: _desktop.quit,
      // Linux trays tell nothing of where their icons are.
      compact: Platform.isWindows,
    ).start();
  }

  void _registerKinds(Set<IntakeKind> disabled) {
    final strings = _container.read(stringsProvider);
    unawaited(
      _desktop.associations.sync(
        targets: {
          for (final kind in IntakeKind.values)
            if (!disabled.contains(kind)) ...kind.targets,
        },
        known: {for (final kind in IntakeKind.values) ...kind.targets},
        texts: (
          description: strings.appDescription,
          magnetName: strings.intakeMagnet,
          torrentName: strings.intakeTorrent,
          containerName: strings.fileTypeContainer,
        ),
      ),
    );
  }
}
