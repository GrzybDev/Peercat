import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';

/// A number that eases to each new value, such as a speed after a poll.
///
/// The motion is bounded and starts only when the value changes, so a
/// screen at rest draws nothing.
class LiveNumber extends StatelessWidget {
  /// Creates the number.
  ///
  /// [value] the value to show.
  /// [format] turns a value into text.
  /// [style] the text's style.
  /// [duration] how long the easing takes.
  const new({
    required this.value,
    required this.format,
    this.style,
    this.duration = Motion.liveNumber,
    super.key,
  });

  /// The value to show.
  final double value;

  /// Turns a value into text.
  final String Function(double value) format;

  /// The text's style.
  final TextStyle? style;

  /// How long the easing takes.
  final Duration duration;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: value),
    duration: motion(context, duration),
    curve: Easing.standard,
    builder: (context, value, _) => Text(format(value), style: style),
  );
}

/// A thin bar of progress that grows to each new value and drops at once,
/// as a bar that went backwards should not pretend to move forward.
class ProgressLine extends StatelessWidget {
  /// Creates the bar.
  ///
  /// [value] the progress from 0 to 1.
  /// [color] the colour of the done part.
  /// [track] the colour of the rest, or none.
  /// [striped] whether the done part is striped, for work on the server
  /// such as verifying.
  /// [height] the bar's thickness.
  const new({
    required this.value,
    required this.color,
    this.track,
    this.striped = false,
    this.height = 3,
    super.key,
  });

  /// The progress from 0 to 1.
  final double value;

  /// The colour of the done part.
  final Color color;

  /// The colour of the rest, or none.
  final Color? track;

  /// Whether the done part is striped.
  final bool striped;

  /// The bar's thickness.
  final double height;

  @override
  Widget build(BuildContext context) => _GrowingValue(
    value: value.clamp(0, 1),
    duration: motion(context, Motion.progress),
    builder: (value, {required moving}) => CustomPaint(
      size: Size.fromHeight(height),
      painter: _LinePainter(
        value: value,
        color: color,
        track: track,
        stripes: striped ? (moving ? value * 40 : 0) : null,
      ),
    ),
  );
}

/// Eases up to a new value linearly and jumps down at once.
class _GrowingValue extends StatefulWidget {
  const new({
    required this.value,
    required this.duration,
    required this.builder,
  });

  final double value;
  final Duration duration;
  final Widget Function(double value, {required bool moving}) builder;

  @override
  State<_GrowingValue> createState() => _GrowingValueState();
}

class _GrowingValueState extends State<_GrowingValue>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late double _from = widget.value;
  late double _to = widget.value;

  double get _current =>
      _controller.isAnimating ? _from + (_to - _from) * _controller.value : _to;

  @override
  void didUpdateWidget(_GrowingValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.duration;
    if (widget.value == _to) return;
    final current = _current;
    _to = widget.value;
    if (_to < current || widget.duration == Duration.zero) {
      _from = _to;
      _controller.stop();
    } else {
      _from = current;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) =>
        widget.builder(_current, moving: _controller.isAnimating),
  );
}

class _LinePainter extends CustomPainter {
  const new({
    required this.value,
    required this.color,
    required this.track,
    required this.stripes,
  });

  final double value;
  final Color color;
  final Color? track;

  /// The stripes' offset, or null for a plain bar.
  final double? stripes;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    if (track case final track?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, radius),
        Paint()..color = track,
      );
    }
    if (value <= 0) return;
    final done = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width * value, size.height),
      radius,
    );
    final stripes = this.stripes;
    if (stripes == null) {
      canvas.drawRRect(done, Paint()..color = color);
      return;
    }
    canvas
      ..save()
      ..clipRRect(done)
      ..drawRect(
        done.outerRect,
        Paint()..color = color.withValues(alpha: 0.35),
      );
    final stripe = Paint()
      ..color = color
      ..strokeWidth = size.height * 1.4;
    const step = 9.0;
    for (var x = -size.height * 2 + stripes % step; x < done.width; x += step) {
      canvas.drawLine(
        Offset(x, size.height * 2),
        Offset(x + size.height * 2, -size.height),
        stripe,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LinePainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.color != color ||
      oldDelegate.track != track ||
      oldDelegate.stripes != stripes;
}
