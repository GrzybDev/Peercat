import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/platform/desktop/windows_associations.dart';

void main() {
  test(
    'opens the default apps settings through the shell, not Explorer',
    () async {
      Uri? launched;
      final associations = WindowsAssociations(
        r'C:\Peercat\peercat.exe',
        launch: (uri) async {
          launched = uri;
          return true;
        },
      );

      await associations.openSystemSettings();

      expect(
        launched.toString(),
        'ms-settings:defaultapps?registeredAppUser=Peercat',
      );
    },
  );
}
