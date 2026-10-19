import 'package:flutter/foundation.dart';
import 'package:tray_manager/tray_manager.dart';

/// The tray icon and its menu.
class TrayService {
  // The icon disappears when its wrapper is garbage-collected, so keep it.
  TrayIcon? _icon;

  /// Shows the tray icon.
  ///
  /// [tooltip] the text shown when hovering over the icon.
  /// [openLabel] the label of the menu item that opens the window.
  /// [quitLabel] the label of the menu item that ends the app.
  /// [onOpen] called on a click on the icon or on the open item.
  /// [onQuit] called on the quit item.
  void start({
    required String tooltip,
    required String openLabel,
    required String quitLabel,
    required VoidCallback onOpen,
    required VoidCallback onQuit,
  }) {
    final icon = TrayIcon.create();
    if (icon == null) return;
    icon
      ..icon = ImageAsset.fromAsset('branding/logo.ico')
      ..setTooltip(tooltip)
      ..setContextMenu(
        Menu.create()!
          ..addItem(_item(openLabel, onOpen))
          ..addSeparator()
          ..addItem(_item(quitLabel, onQuit)),
      )
      ..setContextMenuTrigger(ContextMenuTrigger.rightClicked)
      ..addListener((event) {
        if (event is TrayIconClickedEvent) onOpen();
      })
      ..setVisible(true);
    _icon = icon;
  }

  /// Updates the text shown when hovering over the icon.
  ///
  /// [tooltip] the new text.
  void setTooltip(String tooltip) => _icon?.setTooltip(tooltip);

  /// Removes the icon from the tray.
  void dispose() {
    _icon?.dispose();
    _icon = null;
  }

  static MenuItem _item(String label, VoidCallback onClick) {
    return MenuItem.createWithLabelAndType(label, MenuItemType.normal)!
      ..addListener((event) {
        if (event is MenuItemClickedEvent) onClick();
      });
  }
}
