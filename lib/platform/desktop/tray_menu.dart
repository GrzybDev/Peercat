import 'package:flutter/foundation.dart';

/// An entry of the tray icon's menu, kept apart from the native menu so the
/// menu can be built only when it opens and compared between changes.
@immutable
sealed class TrayEntry {
  const new();
}

/// Whether a menu item shows a check mark.
enum TrayCheck {
  /// No check mark.
  none,

  /// Checked.
  checked,

  /// Checked for some of what it stands for, such as some servers.
  mixed,
}

/// A menu item that does something.
final class TrayItem extends TrayEntry {
  /// Creates the item.
  ///
  /// [label] the text shown.
  /// [onSelected] called when the item is chosen.
  /// [enabled] whether the item can be chosen.
  /// [check] the check mark it shows.
  const new(
    this.label,
    this.onSelected, {
    this.enabled = true,
    this.check = TrayCheck.none,
  });

  /// The text shown.
  final String label;

  /// Called when the item is chosen.
  final VoidCallback onSelected;

  /// Whether the item can be chosen.
  final bool enabled;

  /// The check mark it shows.
  final TrayCheck check;

  // The callback is left out: menus built from the same state are the same
  // menu, and a new closure must not rebuild a native menu.
  @override
  bool operator ==(Object other) =>
      other is TrayItem &&
      other.label == label &&
      other.enabled == enabled &&
      other.check == check;

  @override
  int get hashCode => Object.hash(label, enabled, check);
}

/// A menu item that opens more items.
final class TraySubmenu extends TrayEntry {
  /// Creates the submenu.
  ///
  /// [label] the text shown.
  /// [entries] the items it opens.
  const new(this.label, this.entries);

  /// The text shown.
  final String label;

  /// The items it opens.
  final List<TrayEntry> entries;

  @override
  bool operator ==(Object other) =>
      other is TraySubmenu &&
      other.label == label &&
      listEquals(other.entries, entries);

  @override
  int get hashCode => Object.hash(label, Object.hashAll(entries));
}

/// A line between groups of items.
final class TraySeparator extends TrayEntry {
  /// Creates the line.
  const new();

  @override
  bool operator ==(Object other) => other is TraySeparator;

  @override
  int get hashCode => 0;
}
