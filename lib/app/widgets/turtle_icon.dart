import 'package:material_ui/material_ui.dart';

/// The turtle of the slow mode, which Material Symbols lacks; it takes the
/// colour and size of the surrounding icon theme.
class TurtleIcon extends StatelessWidget {
  /// Creates the icon.
  ///
  /// [size] the icon's side, the theme's by default.
  /// [color] the icon's colour, the theme's by default.
  const new({this.size, this.color, super.key});

  /// The icon's side.
  final double? size;

  /// The icon's colour.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final side = size ?? theme.size ?? 24;
    return CustomPaint(
      size: Size.square(side),
      painter: _TurtlePainter(color ?? theme.color ?? const Color(0xFF000000)),
    );
  }
}

class _TurtlePainter extends CustomPainter {
  const new(this.color);

  final Color color;

  // The design's 24 x 24 glyph: a shell with a hexagon cut out, a head, two
  // legs and a tail.
  static final Path _glyph = Path()
    ..fillType = PathFillType.evenOdd
    ..moveTo(3, 16)
    ..cubicTo(3, 10.8, 7, 7, 11.7, 7)
    ..cubicTo(16.4, 7, 20.3, 10.8, 20.3, 16)
    ..close()
    ..moveTo(9.4, 11.4)
    ..lineTo(10.8, 9.2)
    ..lineTo(12.8, 9.2)
    ..lineTo(14.2, 11.4)
    ..lineTo(12.8, 13.6)
    ..lineTo(10.8, 13.6)
    ..close();
  static final Path _rest = Path()
    ..addOval(Rect.fromCircle(center: const Offset(21.3, 13.6), radius: 2.2))
    ..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(5, 16.8, 3.2, 3.6),
        const Radius.circular(1.3),
      ),
    )
    ..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(14.8, 16.8, 3.2, 3.6),
        const Radius.circular(1.3),
      ),
    )
    ..moveTo(3.2, 14.6)
    ..lineTo(1, 16.2)
    ..lineTo(3.4, 16.2)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas
      ..scale(size.width / 24)
      ..drawPath(_glyph, paint)
      ..drawPath(_rest, paint);
  }

  @override
  bool shouldRepaint(_TurtlePainter oldDelegate) => oldDelegate.color != color;
}
