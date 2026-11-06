import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/widgets/live_values.dart';
import 'package:peercat/core/format.dart';

/// Which way data moves.
enum Direction {
  /// To the server.
  down,

  /// From the server to others.
  up,
}

/// The large speeds of both directions, side by side.
class SpeedFigures extends StatelessWidget {
  /// Creates the figures.
  ///
  /// [down] the download speed in bytes per second.
  /// [up] the upload speed in bytes per second.
  const new({required this.down, required this.up, super.key});

  /// The download speed in bytes per second.
  final int down;

  /// The upload speed in bytes per second.
  final int up;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Wrap(
      spacing: 18,
      crossAxisAlignment: .end,
      children: [
        SpeedFigure(rate: down, direction: .down, style: text.displayLarge!),
        SpeedFigure(
          rate: up,
          direction: .up,
          style: text.displayMedium!.copyWith(fontSize: 34),
        ),
      ],
    );
  }
}

/// A speed with its direction's disc and a unit set smaller, easing to each
/// new value.
class SpeedFigure extends StatelessWidget {
  /// Creates the figure.
  ///
  /// [rate] the speed in bytes per second.
  /// [direction] which way data moves.
  /// [style] the number's style; the unit and the disc follow its size.
  const new({
    required this.rate,
    required this.direction,
    required this.style,
    super.key,
  });

  /// The speed in bytes per second.
  final int rate;

  /// Which way data moves.
  final Direction direction;

  /// The number's style.
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final formats = Formats.of(context);
    final size = style.fontSize ?? 20;
    final color = direction == .down ? colors.down : colors.up;
    final unit = formats.speedMeasure(rate).unit;
    // In a narrow card the figure shrinks rather than overflowing.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        mainAxisSize: .min,
        spacing: size * 0.18,
        children: [
          Container(
            width: size * 0.62,
            height: size * 0.62,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(
              direction == .down
                  ? Symbols.arrow_downward_rounded
                  : Symbols.arrow_upward_rounded,
              size: size * 0.44,
              color: colors.onDirection,
              weight: 700,
            ),
          ),
          Row(
            mainAxisSize: .min,
            crossAxisAlignment: .baseline,
            textBaseline: TextBaseline.alphabetic,
            spacing: size * 0.16,
            children: [
              LiveNumber(
                value: rate.toDouble(),
                format: (value) => formats.speedMeasure(value.round()).value,
                style: style,
              ),
              Text(
                unit,
                style: style.copyWith(
                  fontSize: size * 0.4,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0,
                  color: colors.muted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
