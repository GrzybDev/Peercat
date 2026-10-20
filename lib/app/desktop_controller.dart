import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/features/tray/tray_controller.dart';
import 'package:peercat/platform/desktop/autostart_service.dart';
import 'package:peercat/platform/desktop/desktop_services.dart';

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
/// key combination that shows the window and starting with the system.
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
      );
    await TrayController(
      _container,
      tray: _desktop.tray,
      window: _desktop.window,
      darkTaskbar: _desktop.system.darkTaskbar,
      quit: _desktop.quit,
    ).start();
  }
}
