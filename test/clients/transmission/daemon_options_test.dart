import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/transmission/daemon_options.dart';
import 'package:peercat/domain/server_settings.dart';

void main() {
  test('a speed limit under one of the daemon units is sent as one, as 0 '
      'would let nothing through', () {
    expect(
      daemonValues(
        const DaemonOptions(slowDownloadLimit: 400, uploadLimit: 51200),
        jsonRpc: true,
        speedUnit: 1024,
      ),
      {'speed_limit_up': 50, 'alt_speed_down': 1},
    );
  });
}
