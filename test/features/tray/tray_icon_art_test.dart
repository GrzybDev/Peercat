import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/features/tray/tray_icon_art.dart';

void main() {
  testWidgets('draws the icon at the size the tray asks for', (tester) async {
    final png = await tester.runAsync(
      () => drawTrayIcon(size: 24, dark: true, attention: 12),
    );
    final codec = await tester.runAsync(() => ui.instantiateImageCodec(png!));
    final frame = await tester.runAsync(codec!.getNextFrame);
    expect((frame!.image.width, frame.image.height), (24, 24));
  });
}
