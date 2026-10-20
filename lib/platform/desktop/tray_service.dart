import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nativeapi/nativeapi.dart';
import 'package:peercat/platform/desktop/tray_menu.dart';

/// The tray icon with its tooltip and menu.
///
/// On Windows the menu is built when it opens, so state changes in between
/// cost nothing; on Linux the tray host reads the menu over D-Bus whenever
/// it likes, so the menu is rebuilt when its entries change.
class TrayService {
  // The icon disappears when its wrapper is garbage-collected, so keep it.
  TrayIcon? _icon;
  VoidCallback? _create;
  List<TrayEntry> Function()? _entries;
  List<TrayEntry>? _shownEntries;
  String? _tooltip;
  Uint8List? _iconPng;

  static bool get _menuOnOpen => defaultTargetPlatform == .windows;

  /// Shows the tray icon.
  ///
  /// [icon] a PNG image of the icon.
  /// [tooltip] the text shown when hovering over the icon.
  /// [entries] builds the menu from the current state.
  /// [onClick] called on a click on the icon.
  /// [onDoubleClick] called on a double click on the icon.
  void start({
    required Uint8List icon,
    required String tooltip,
    required List<TrayEntry> Function() entries,
    required VoidCallback onClick,
    required VoidCallback onDoubleClick,
  }) {
    _create = () => start(
      icon: _iconPng ?? icon,
      tooltip: _tooltip ?? tooltip,
      entries: entries,
      onClick: onClick,
      onDoubleClick: onDoubleClick,
    );
    final tray = TrayIcon.create();
    if (tray == null) return;
    _icon = tray;
    _entries = entries;
    _tooltip = null;
    setIcon(icon);
    setTooltip(tooltip);
    tray
      ..setContextMenuTrigger(
        _menuOnOpen ? ContextMenuTrigger.none : ContextMenuTrigger.rightClicked,
      )
      ..addListener((event) {
        switch (event) {
          case TrayIconClickedEvent():
            onClick();
          case TrayIconDoubleClickedEvent():
            onDoubleClick();
          case TrayIconRightClickedEvent() when _menuOnOpen:
            _open();
          case TrayIconRightClickedEvent():
        }
      })
      ..setVisible(true);
    if (!_menuOnOpen) menuChanged();
  }

  /// Replaces the icon.
  ///
  /// [png] a PNG image of the icon.
  void setIcon(Uint8List png) {
    _iconPng = png;
    final image = Image.fromBase64(base64Encode(png));
    if (image != null) _icon?.icon = image;
  }

  /// Updates the text shown when hovering over the icon.
  ///
  /// [tooltip] the new text.
  void setTooltip(String tooltip) {
    if (tooltip == _tooltip) return;
    _tooltip = tooltip;
    _icon?.setTooltip(tooltip);
  }

  /// Where the icon is and the free part of its screen, in logical pixels,
  /// or null when the tray does not tell.
  ({Rectangle icon, Rectangle workArea})? place() {
    final icon = _icon?.getBounds();
    if (icon == null || icon.width <= 0) return null;
    final centre = (x: icon.x + icon.width / 2, y: icon.y + icon.height / 2);
    for (final display in DisplayManager.instance.getAll()) {
      final (position, size) = (display.position, display.size);
      if (centre.x >= position.x &&
          centre.x < position.x + size.width &&
          centre.y >= position.y &&
          centre.y < position.y + size.height) {
        return (icon: icon, workArea: display.workArea);
      }
    }
    return null;
  }

  /// Shows or hides the icon, which keeps its menu and tooltip.
  ///
  /// [visible] whether the icon is in the tray.
  void setVisible({required bool visible}) => _icon?.setVisible(visible);

  /// Tells the tray that the menu's entries may have changed.
  void menuChanged() {
    final icon = _icon;
    final entries = _entries?.call();
    if (_menuOnOpen ||
        icon == null ||
        entries == null ||
        listEquals(entries, _shownEntries)) {
      return;
    }
    _shownEntries = entries;
    icon.setContextMenu(_menu(entries));
  }

  /// Creates the icon again as it was, so it registers with a tray that
  /// appeared after it.
  void recreate() {
    final create = _create;
    if (create == null) return;
    dispose();
    _shownEntries = null;
    create();
  }

  /// Removes the icon from the tray.
  void dispose() {
    _icon?.dispose();
    _icon = null;
    _shownEntries = null;
  }

  void _open() {
    final icon = _icon;
    final entries = _entries?.call();
    if (icon == null || entries == null) return;
    icon
      ..setContextMenu(_menu(entries))
      ..openContextMenu();
  }

  static Menu _menu(List<TrayEntry> entries) {
    final menu = Menu.create()!;
    for (final entry in entries) {
      switch (entry) {
        case TraySeparator():
          menu.addSeparator();
        case TraySubmenu(:final label, entries: final children):
          menu.addItem(
            MenuItem.createWithLabelAndType(_label(label), .submenu)!
              ..submenu = _menu(children),
          );
        case TrayItem(
          :final label,
          :final onSelected,
          :final enabled,
          :final check,
        ):
          menu.addItem(
            MenuItem.createWithLabelAndType(
                _label(label),
                check == .none ? .normal : .checkbox,
              )!
              ..isEnabled = enabled
              ..state = switch (check) {
                .none => .unchecked,
                .checked => .checked,
                .mixed => .mixed,
              }
              ..addListener((event) {
                if (event is MenuItemClickedEvent) onSelected();
              }),
          );
      }
    }
    return menu;
  }

  // Windows menus underline the letter after "&" and D-Bus menus the one
  // after "_"; a server's name must show as typed.
  static String _label(String label) => switch (defaultTargetPlatform) {
    .windows => label.replaceAll('&', '&&'),
    .linux => label.replaceAll('_', '__'),
    _ => label,
  };
}
