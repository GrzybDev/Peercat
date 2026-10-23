import 'package:material_ui/material_ui.dart';

/// Margins and gaps of the design's 4 px grid.
abstract final class Spacing {
  /// The side margin of a page on a phone.
  static const double phoneMargin = 16;

  /// The side margin of a page on a desktop.
  static const double desktopMargin = 18;

  /// The gap between cards.
  static const double cardGap = 12;

  /// The space above a group overline.
  static const double overlineGap = 16;
}

/// Heights of controls and rows.
abstract final class Sizes {
  /// The smallest touch target, in both directions.
  static const double minTarget = 44;

  /// A button on a phone.
  static const double button = 48;

  /// A button on a desktop.
  static const double desktopButton = 34;

  /// A table row on a desktop.
  static const double tableRow = 28;

  /// A menu item.
  static const double menuItem = 32;
}

/// Corner radii; pills use a [StadiumBorder].
abstract final class Radii {
  /// Progress bars.
  static const double progress = 3;

  /// Tags and labels.
  static const double tag = 6;

  /// Countdown timers.
  static const double timer = 8;

  /// Desktop menu items.
  static const double menuItem = 6;

  /// Desktop tooltips.
  static const double tooltip = 7;

  /// Desktop buttons.
  static const double desktopButton = 9;

  /// Desktop menus.
  static const double menu = 10;

  /// Small chips.
  static const double smallChip = 10;

  /// Chips and the 38 px monogram in cards.
  static const double chip = 12;

  /// Text fields.
  static const double field = 13;

  /// Buttons and snack bars.
  static const double button = 14;

  /// Choice tiles and value grids.
  static const double tile = 16;

  /// Groups, cards and the attention queue.
  static const double group = 18;

  /// Server cards.
  static const double serverCard = 20;

  /// Dialogs.
  static const double dialog = 26;

  /// The top corners of sheets.
  static const double sheet = 28;
}

/// Durations of the design's animations, each with the [Easing] curve its
/// documentation names.
///
/// Under reduced motion ([MediaQuery.disableAnimationsOf]) the animations
/// jump to their end; the countdowns keep their length.
abstract final class Motion {
  /// A sheet sliding in or stretching, with [Easing.emphasizedDecelerate].
  static const sheetIn = Duration(milliseconds: 320);

  /// A sheet or dialog closing, with [Easing.emphasizedAccelerate].
  static const sheetOut = Duration(milliseconds: 200);

  /// A list row entering, with [Easing.standardDecelerate].
  static const rowIn = Duration(milliseconds: 220);

  /// The delay between entering rows, for the first [rowStaggerLimit] rows.
  static const rowStagger = Duration(milliseconds: 30);

  /// How many rows enter one after another.
  static const rowStaggerLimit = 8;

  /// How far an entering row travels, in pixels.
  static const double rowInOffset = 8;

  /// A removed row collapsing once the server confirms, or a row growing
  /// as its item comes into the list, with [Easing.standard].
  static const rowCollapse = Duration(milliseconds: 250);

  /// A row lighting up as its item comes into the list and fading, with
  /// [Easing.standard].
  static const arrival = Duration(milliseconds: 900);

  /// The countdown before an item leaves the list, with undo, linear.
  static const removalCountdown = Duration(seconds: 5);

  /// A progress bar or ring growing to its new value, linear; it drops at
  /// once.
  static const progress = Duration(milliseconds: 800);

  /// A live number such as a speed changing, with [Easing.standard].
  static const liveNumber = Duration(milliseconds: 400);

  /// A new point appearing on the speed chart, linear.
  static const chartPoint = Duration(milliseconds: 300);

  /// A switch, tile or chip changing, with [Easing.standard].
  static const toggle = Duration(milliseconds: 150);

  /// How long the undo bar stays.
  static const undoVisible = Duration(seconds: 5);

  /// The drag and drop overlay entering, with [Easing.standardDecelerate].
  static const dropIn = Duration(milliseconds: 160);

  /// A drop target lighting up, with [Easing.standardDecelerate].
  static const dropHighlight = Duration(milliseconds: 120);
}
