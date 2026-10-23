import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/domain/item.dart';

/// The outline of a state glyph, which tells the kind of state apart.
enum StateShape {
  /// A circle: something is under way.
  circle,

  /// A rounded square: something stands still or waits.
  square,

  /// A rounded square with a dashed outline: waiting in a queue.
  dashedSquare,

  /// A circle with a dotted outline: processing data on the server.
  dottedCircle,
}

/// How an item state looks, so that it never rests on colour alone.
final class const StateStyle({
  /// The Material Symbols Rounded icon of the state.
  required final IconData icon,

  /// The outline of the glyph.
  required final StateShape shape,

  /// The fill of the glyph.
  required final Color background,

  /// The colour of the icon.
  required final Color foreground,

  /// The colour of the item's progress bar, which is striped when the shape
  /// is [StateShape.dottedCircle].
  required final Color bar,

  /// The colour of the dashed or dotted outline, if the shape has one.
  final Color? outline,
}) {
  /// Creates the look.
  this;

  /// The look of [state] in the theme of [colors].
  ///
  /// [state] the state to show.
  /// [colors] the tokens of the current theme.
  factory of(ItemState state, PeercatColors colors) => switch (state) {
    .downloading => StateStyle(
      icon: Symbols.arrow_downward_rounded,
      shape: .circle,
      background: colors.downSoft,
      foreground: colors.down,
      bar: colors.down,
    ),
    .seeding => StateStyle(
      icon: Symbols.arrow_upward_rounded,
      shape: .circle,
      background: colors.upSoft,
      foreground: colors.upText,
      bar: colors.up,
    ),
    .stopped => StateStyle(
      icon: Symbols.pause_rounded,
      shape: .square,
      background: colors.sunk,
      foreground: colors.muted,
      bar: colors.faint,
    ),
    .queued => StateStyle(
      icon: Symbols.schedule_rounded,
      shape: .dashedSquare,
      background: Colors.transparent,
      foreground: colors.muted,
      bar: colors.faint,
      outline: colors.line2,
    ),
    .collected => StateStyle(
      icon: Symbols.move_to_inbox_rounded,
      shape: .dashedSquare,
      background: colors.accentSoft,
      foreground: colors.accentText,
      bar: colors.accent,
      outline: colors.accent,
    ),
    .verifying => StateStyle._processing(Symbols.sync_rounded, colors),
    .waitingForHost => StateStyle(
      icon: Symbols.hourglass_top_rounded,
      shape: .square,
      background: colors.attnSoft,
      foreground: colors.attnText,
      bar: colors.attn,
    ),
    .waitingForUser => StateStyle(
      icon: Symbols.pin_rounded,
      shape: .square,
      background: colors.attnFill,
      foreground: colors.onAttn,
      bar: colors.attn,
    ),
    .extracting => StateStyle._processing(Symbols.unarchive_rounded, colors),
    .finished => StateStyle(
      icon: Symbols.check_rounded,
      shape: .circle,
      background: colors.goodSoft,
      foreground: colors.good,
      bar: colors.good,
    ),
    .error => StateStyle(
      icon: Symbols.priority_high_rounded,
      shape: .square,
      background: colors.bad,
      foreground: colors.onBad,
      bar: colors.bad,
    ),
  };

  /// The softer look of an item or link whose file a host no longer offers.
  ///
  /// [colors] the tokens of the current theme.
  factory offline(PeercatColors colors) => StateStyle(
    icon: Symbols.link_off_rounded,
    shape: .square,
    background: colors.badSoft,
    foreground: colors.badText,
    bar: colors.bad,
  );

  factory _processing(IconData icon, PeercatColors colors) => StateStyle(
    icon: icon,
    shape: .dottedCircle,
    background: colors.accentSoft,
    foreground: colors.accentText,
    bar: colors.accent,
    outline: colors.accent.withValues(alpha: 0.6),
  );

  /// The icon variation of state glyphs: filled, weight 600, optical size 20.
  IconThemeData get iconTheme => IconThemeData(
    color: foreground,
    fill: 1,
    weight: 600,
    grade: 0,
    opticalSize: 20,
  );
}
