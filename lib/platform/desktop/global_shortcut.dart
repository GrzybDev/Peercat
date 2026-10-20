import 'package:flutter/foundation.dart';
import 'package:nativeapi/nativeapi.dart' as na;

/// A key combination that reaches Peercat from any program: a hot key on
/// Windows and a key grab on X11; Wayland offers none.
class GlobalShortcut {
  // Kept, as the shortcut lets go of its key when its wrapper is collected.
  na.Shortcut? _shortcut;
  String? _accelerator;
  VoidCallback? _onPressed;
  bool _listening = false;

  /// Whether this desktop lets programs take global key combinations.
  bool get isSupported => na.ShortcutManager.instance.isSupported();

  /// Takes a key combination, giving up the one taken before.
  ///
  /// [accelerator] the combination, such as `Ctrl+Alt+P`, or empty for
  /// none.
  /// [onPressed] called when the combination is pressed.
  /// Returns whether the combination is Peercat's now; another program may
  /// hold it.
  bool set(String accelerator, VoidCallback onPressed) {
    const manager = na.ShortcutManager.instance;
    if (_accelerator case final previous?) {
      manager.unregisterWithAccelerator(previous);
    }
    _shortcut = null;
    _accelerator = null;
    _onPressed = onPressed;
    if (accelerator.isEmpty || !manager.isValidAccelerator(accelerator)) {
      return accelerator.isEmpty;
    }
    // A callback of the shortcut's own runs inside the hot key's message, and
    // what it awaits waits for the app's next event, which a window hidden
    // in the tray may not have for a while; an event of the manager comes
    // as a message of its own.
    if (!_listening) {
      _listening = true;
      manager.addListener((event) {
        if (event is na.ShortcutActivatedEvent &&
            event.accelerator == _accelerator) {
          _onPressed?.call();
        }
      });
    }
    _shortcut = manager.registerWithOptions(
      na.ShortcutOptions(
        accelerator: accelerator,
        description: 'Peercat',
        scope: .global,
        enabled: true,
      ),
    );
    if (_shortcut != null) _accelerator = accelerator;
    return _shortcut != null;
  }
}
