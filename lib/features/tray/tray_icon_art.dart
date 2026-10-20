import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/widgets/cat_logo.dart';

// A plain head with a bold, dark prompt stays legible at 16 pixels; on a
// light taskbar the colours swap.
const _dark = Color(0xFF1B1F24);
const _light = Color(0xFFFFFFFF);

/// Draws the tray icon: the cat's head, white on a dark taskbar and dark on
/// a light one, or in the logo's colours where the panel's colour is not
/// known, with the number of what needs attention.
///
/// [size] the side of the icon in pixels, as the tray shows it.
/// [dark] whether the taskbar is dark.
/// [attention] how many things need attention; none shows no badge.
/// [brand] whether to draw the logo's colours, which show on any panel.
/// Returns the icon as a PNG image.
Future<Uint8List> drawTrayIcon({
  required int size,
  required bool dark,
  required int attention,
  bool brand = false,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final side = size.toDouble();
  CatLogo.paintStill(
    canvas,
    Size.square(side),
    head: brand ? PeercatColors.light.accent : (dark ? _light : _dark),
    eye: brand || !dark ? _light : _dark,
    cursor: brand ? PeercatColors.light.up : (dark ? _dark : _light),
    stroke: 3,
  );
  if (attention > 0) _paintBadge(canvas, side, attention);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

// An amber pill in the top right corner, cut out of the head so it stays
// apart from it; more than nine show as "9+".
void _paintBadge(Canvas canvas, double side, int count) {
  const colors = PeercatColors.light;
  final label = count > 9 ? '9+' : '$count';
  final height = side * 0.62;
  final text = TextPainter(
    text: TextSpan(
      text: label,
      style: TextStyle(
        color: colors.onAttn,
        fontFamily: 'Archivo',
        fontSize: height * 0.82,
        fontWeight: FontWeight.w800,
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = (text.width + height * 0.4).clamp(height, side);
  final pill = RRect.fromRectAndRadius(
    Rect.fromLTWH(side - width, 0, width, height),
    Radius.circular(height / 2),
  );
  canvas
    ..drawRRect(pill.inflate(side * 0.06), Paint()..blendMode = BlendMode.clear)
    ..drawRRect(pill, Paint()..color = colors.attnFill);
  text
    ..paint(canvas, pill.center - Offset(text.width / 2, text.height / 2))
    ..dispose();
}
