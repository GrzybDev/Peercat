import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/desktop/tray_menu.dart';

void main() {
  test('menus built from the same state are equal whatever their actions '
      'do, so the native menu is not rebuilt for nothing', () {
    List<TrayEntry> build(void Function() action, {bool slowMode = false}) => [
      TrayItem('Open Peercat', action),
      const TraySeparator(),
      TraySubmenu('Download limit', [
        TrayItem('No limit', action, check: .checked),
        TrayItem('5 MB/s', action),
      ]),
      TrayItem('Slow mode', action, check: slowMode ? .checked : .none),
    ];

    expect(build(() {}), build(() {}));
    expect(build(() {}), isNot(build(() {}, slowMode: true)));
    expect(
      [
        TraySubmenu('Servers', [TrayItem('NAS', () {})]),
      ],
      isNot([
        TraySubmenu('Servers', [TrayItem('NAS', () {}, enabled: false)]),
      ]),
    );
  });
}
