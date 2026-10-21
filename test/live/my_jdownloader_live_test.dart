// Signs in to My.JDownloader and reads a device, changing nothing on it:
// PEERCAT_MYJD_EMAIL=... PEERCAT_MYJD_PASSWORD=... flutter test test/live
// PEERCAT_MYJD_DEVICE picks a device by name; the first one otherwise.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/jdownloader/jdownloader_client.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_transport.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/client_factory.dart';

void main() {
  final environment = Platform.environment;
  final email = environment['PEERCAT_MYJD_EMAIL'];
  final password = environment['PEERCAT_MYJD_PASSWORD'];

  test(
    'reads the downloads of a device in a real account without changing them',
    () async {
      final signIn = await MyJDownloaderSession.signIn(
        email: email!,
        password: password!,
        appKey: peercatIdentifier,
      );
      final wanted = environment['PEERCAT_MYJD_DEVICE'];
      final device = signIn.devices.firstWhere(
        (device) => wanted == null || device.name == wanted,
      );
      final client = JDownloaderClient.myJDownloader(
        serverId: 'live',
        connection: MyJDownloaderConnection(
          email: email,
          deviceId: device.id,
          deviceName: device.name,
        ),
        secrets: signIn.secrets,
        appKey: peercatIdentifier,
      );
      addTearDown(client.close);
      final session = MyJDownloaderSession(
        signIn.secrets,
        appKey: peercatIdentifier,
      );
      addTearDown(session.relay.dio.close);

      final info = await client.connect();
      final snapshot = await client.poll();
      final direct = (await client.checkDirectConnection())!;
      final appKey = await session.appKeyOnServer();

      expect(info.kind, ClientKind.jdownloader);
      final seen =
          'JDownloader ${info.version} on "${device.name}" via ${info.route}: '
          '${snapshot.items.length} packages, '
          '${snapshot.attention.length} waiting for a person';
      // The point of a live check is what it saw.
      // ignore: avoid_print
      print(
        [
          seen,
          'App key sent "$peercatIdentifier", the server holds "$appKey"',
          'Direct connection mode ${direct.mode}:',
          for (final check in direct.addresses) '  ${_describe(check)}',
        ].join('\n'),
      );
      // My.JDownloader keeps app keys in lower case.
      expect(appKey, equalsIgnoringCase(peercatIdentifier));
    },
    skip: email == null || password == null
        ? 'Needs PEERCAT_MYJD_EMAIL and PEERCAT_MYJD_PASSWORD'
        : false,
  );
}

String _describe(DirectAddressCheck check) {
  final address = '${check.host}:${check.port}';
  return switch ((check.reached, check.failure)) {
    (final Uri reached, _) => '$address answered at $reached',
    (_, Unreachable(:final cause)) => '$address unreachable: $cause',
    (_, final Object failure) => '$address failed: ${failure.runtimeType}',
    _ => '$address did not answer',
  };
}
