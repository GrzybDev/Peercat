import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi_flutter/nativeapi_flutter.dart' show Rectangle;
import 'package:peercat/app/theme/peercat_theme.dart';
import 'package:peercat/app/window_title_bar.dart';
import 'package:peercat/l10n/app_localizations.dart';
import 'package:peercat/platform/desktop/window_service.dart';

import '../support/fake_window.dart';

void main() {
  testWidgets('the snap layouts stay on the maximise button as the window '
      'widens, also without the title bar building again', (tester) async {
    final window = FakeWindow(
      const Rectangle(x: 0, y: 0, width: 1000, height: 600),
    );
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: PeercatTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Align(
          alignment: Alignment.topCenter,
          child: WindowTitleBar(
            window: WindowService(window, firstFrameRasterized: Future.value()),
          ),
        ),
      ),
    );

    // Minimise, maximise and close are 46 px each at the right edge.
    expect(window.maximizeButton?.x, 1000 - 2 * 46);

    await tester.binding.setSurfaceSize(const Size(1240, 600));
    await tester.pump();

    expect(window.maximizeButton?.x, 1240 - 2 * 46);
    expect(window.maximizeButton?.width, 46);
  }, variant: TargetPlatformVariant.only(.windows));
}
