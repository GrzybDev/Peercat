import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/widgets/motion.dart';

/// Peercat's mark: a cat's head with the eyes of a terminal prompt, `>_`.
///
/// With [animate] it plays its greeting once: the head pops in, the `>`
/// draws in, the `_` blinks like a cursor and an ear twitches. Under reduced
/// motion it stands still.
class CatLogo extends StatefulWidget {
  /// Creates the mark.
  ///
  /// [size] the side of the square it fills.
  /// [animate] whether it plays its greeting when it appears.
  const new({this.size = 28, this.animate = false, super.key});

  /// The side of the square it fills.
  final double size;

  /// Whether it plays its greeting when it appears.
  final bool animate;

  /// How long the greeting takes.
  static const greeting = Duration(milliseconds: 1500);

  /// Paints the mark standing still, for images made outside the widget
  /// tree such as the tray icon.
  ///
  /// [canvas] the canvas to paint on.
  /// [size] the square the mark fills.
  /// [head] the colour of the head.
  /// [eye] the colour of the `>`.
  /// [cursor] the colour of the `_`.
  /// [stroke] the width of the `>` and the `_` in the mark's 32-unit grid;
  /// small icons read better with bolder ones.
  static void paintStill(
    Canvas canvas,
    Size size, {
    required Color head,
    required Color eye,
    required Color cursor,
    double stroke = 2.5,
  }) => _CatPainter(
    const AlwaysStoppedAnimation(1),
    head: head,
    eye: eye,
    cursor: cursor,
    strokeWidth: stroke,
  ).paint(canvas, size);

  @override
  State<CatLogo> createState() => _CatLogoState();
}

class _CatLogoState extends State<CatLogo> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: CatLogo.greeting,
    value: 1,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || !widget.animate) return;
    _started = true;
    if (!reducedMotion(context)) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _CatPainter(
          _controller,
          head: colors.accent,
          eye: const Color(0xFFFFFFFF),
          cursor: colors.up,
        ),
      ),
    );
  }
}

class _CatPainter extends CustomPainter {
  new(
    this.progress, {
    required this.head,
    required this.eye,
    required this.cursor,
    this.strokeWidth = 2.5,
  }) : super(repaint: progress);

  final Animation<double> progress;
  final Color head;
  final Color eye;
  final Color cursor;
  final double strokeWidth;

  // The mark's paths in its 32 x 32 design grid.
  static final Path _head = Path()
    ..moveTo(5.2, 13.6)
    ..lineTo(4.4, 5.3)
    ..cubicTo(4.3, 4.1, 5.4, 3.4, 6.4, 4)
    ..lineTo(12, 8.3)
    ..cubicTo(14.6, 7.6, 17.4, 7.6, 20, 8.3)
    ..lineTo(25.6, 4)
    ..cubicTo(26.6, 3.4, 27.7, 4.1, 27.6, 5.3)
    ..lineTo(26.8, 13.6)
    ..cubicTo(28.2, 15.4, 29, 17.5, 29, 19.8)
    ..cubicTo(29, 26, 23.2, 29.8, 16, 29.8)
    ..cubicTo(8.8, 29.8, 3, 26, 3, 19.8)
    ..cubicTo(3, 17.5, 3.8, 15.4, 5.2, 13.6)
    ..close();
  static final Path _prompt = Path()
    ..moveTo(9.5, 16.4)
    ..lineTo(13.2, 19.1)
    ..lineTo(9.5, 21.8);
  static final Path _underscore = Path()
    ..moveTo(17.7, 21.9)
    ..lineTo(23.1, 21.9);

  // The right ear swings about its base; the band below the cut overlaps
  // the head, so a small turn leaves no seam.
  static const _earCut = Rect.fromLTRB(19.5, 0, 32, 9.6);
  static const _earOverlap = Rect.fromLTRB(19.5, 0, 32, 11.2);
  static const _earPivot = Offset(24.5, 10.2);

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value * CatLogo.greeting.inMilliseconds;
    double phase(double start, double length) =>
        ((t - start) / length).clamp(0.0, 1.0);

    final pop = Curves.elasticOut.transform(phase(0, 650));
    final scale = 0.55 + 0.45 * pop;
    final grid = size.width / 32;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(grid * scale)
      ..translate(-16, -17);

    final headPaint = Paint()..color = head.withValues(alpha: phase(0, 160));
    final twitch = phase(950, 260);
    final angle = -sin(twitch * pi) * 0.22;
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(const Rect.fromLTWH(-4, -4, 40, 40))
          ..addRect(_earCut),
      )
      ..drawPath(_head, headPaint)
      ..restore()
      ..save()
      ..translate(_earPivot.dx, _earPivot.dy)
      ..rotate(angle)
      ..translate(-_earPivot.dx, -_earPivot.dy)
      ..clipRect(_earOverlap)
      ..drawPath(_head, headPaint)
      ..restore();

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final drawn = Curves.easeOutCubic.transform(phase(300, 320));
    if (drawn > 0) {
      for (final metric in _prompt.computeMetrics()) {
        canvas.drawPath(
          metric.extractPath(0, metric.length * drawn),
          stroke..color = eye,
        );
      }
    }
    // Three blinks of a terminal cursor, then it stays lit.
    final blink = t >= 620 && t < 1300 && ((t - 620) ~/ 115).isOdd;
    if (t >= 620 && !blink) {
      canvas.drawPath(_underscore, stroke..color = cursor);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CatPainter oldDelegate) =>
      oldDelegate.head != head ||
      oldDelegate.eye != eye ||
      oldDelegate.cursor != cursor ||
      oldDelegate.strokeWidth != strokeWidth;
}
