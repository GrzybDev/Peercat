import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// The WCAG contrast ratio of two opaque colours.
///
/// [a] one colour.
/// [b] the other colour.
double contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

/// The CIE76 distance of two colours in CIELAB, where about 2 is the smallest
/// visible difference.
///
/// [a] one colour.
/// [b] the other colour.
double distance(Color a, Color b) {
  final (p, q) = (_lab(a), _lab(b));
  return sqrt(pow(p.l - q.l, 2) + pow(p.a - q.a, 2) + pow(p.b - q.b, 2));
}

({double l, double a, double b}) _lab(Color color) {
  double linear(double c) =>
      c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4).toDouble();
  double f(double t) =>
      t > 216 / 24389 ? pow(t, 1 / 3).toDouble() : (24389 / 27 * t + 16) / 116;
  final (r, g, b) = (linear(color.r), linear(color.g), linear(color.b));
  final x = f((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047);
  final y = f(0.2126 * r + 0.7152 * g + 0.0722 * b);
  final z = f((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883);
  return (l: 116 * y - 16, a: 500 * (x - y), b: 200 * (y - z));
}
