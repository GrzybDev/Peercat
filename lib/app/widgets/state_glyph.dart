import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/state_style.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/domain/item.dart';

/// The glyph of an item's state: its shape and icon tell the state apart
/// without colour; a change of state swaps it with a short scale and fade.
class StateGlyph extends StatelessWidget {
  /// Creates the glyph.
  ///
  /// [state] the state shown.
  /// [size] the glyph's side.
  /// [queuePosition] the place in the queue shown on queued items, from 1.
  /// [style] replaces the state's look, as for a file no longer offered.
  /// [label] what the glyph tells a screen reader where it alone shows the
  /// state or says more than the text beside it; without one the glyph
  /// stays out of the semantics tree.
  /// [busy] whether a spinner takes the icon's place while the item moves.
  const new(
    this.state, {
    this.size = 36,
    this.queuePosition,
    this.style,
    this.label,
    this.busy = false,
    super.key,
  });

  /// The state shown.
  final ItemState state;

  /// The glyph's side.
  final double size;

  /// The place in the queue shown on queued items, from 1.
  final int? queuePosition;

  /// Replaces the state's look.
  final StateStyle? style;

  /// What the glyph tells a screen reader.
  final String? label;

  /// Whether a spinner takes the icon's place.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final style = this.style ?? StateStyle.of(state, PeercatColors.of(context));
    final glyph = SizedBox.square(
      key: ValueKey((state, style.icon, busy)),
      dimension: size,
      child: CustomPaint(
        painter: _GlyphPainter(style, radius: size * 0.3),
        child: busy
            ? Padding(
                padding: EdgeInsets.all(size * 0.25),
                child: CircularProgressIndicator(
                  strokeWidth: max(1.5, size / 14),
                  color: style.foreground,
                ),
              )
            : IconTheme(
                data: style.iconTheme.copyWith(size: size * 0.55),
                child: Icon(style.icon),
              ),
      ),
    );
    final position = queuePosition;
    final shown = SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: .none,
        children: [
          AnimatedSwitcher(
            duration: motion(context, Motion.toggle),
            switchInCurve: Easing.standardDecelerate,
            switchOutCurve: Easing.standardAccelerate,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.6, end: 1).animate(animation),
                child: child,
              ),
            ),
            child: glyph,
          ),
          if (state == .queued && position != null)
            Positioned(
              right: -3,
              bottom: -3,
              child: _QueueBadge(position: position, size: size * 0.42),
            ),
        ],
      ),
    );
    final silent = ExcludeSemantics(child: shown);
    return label == null
        ? silent
        : Semantics(label: label, image: true, child: silent);
  }
}

class _QueueBadge extends StatelessWidget {
  const new({required this.position, required this.size});

  final int position;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return Container(
      constraints: BoxConstraints(minWidth: size, minHeight: size),
      padding: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: colors.ink2,
        borderRadius: BorderRadius.circular(size / 2),
        border: Border.all(color: colors.surface, width: 1.5),
      ),
      alignment: Alignment.center,
      child: Text(
        '$position',
        style: TextStyle(
          color: colors.surface,
          fontSize: size * 0.62,
          height: 1,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const new(this.style, {required this.radius});

  final StateStyle style;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final round = style.shape == .circle || style.shape == .dottedCircle;
    final shape = round
        ? RRect.fromRectAndRadius(rect, Radius.circular(size.width / 2))
        : RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(shape, Paint()..color = style.background);
    final outline = style.outline;
    if (outline == null) return;
    final paint = Paint()
      ..color = outline
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final path = Path()..addRRect(shape.deflate(0.8));
    final dash = style.shape == .dottedCircle ? 0.1 : 4.0;
    final gap = style.shape == .dottedCircle ? 3.2 : 3.0;
    for (final metric in path.computeMetrics()) {
      for (
        var distance = 0.0;
        distance < metric.length;
        distance += dash + gap
      ) {
        canvas.drawPath(
          metric.extractPath(distance, min(distance + dash, metric.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) =>
      oldDelegate.style.background != style.background ||
      oldDelegate.style.outline != style.outline ||
      oldDelegate.style.shape != style.shape;
}
