// Records the fixtures from a disposable JDownloader whose local API is on:
// PEERCAT_JDOWNLOADER=http://127.0.0.1:13128 flutter test <this file>
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_local_transport.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';

import 'support/recorded_api.dart';

void main() {
  final address = Platform.environment['PEERCAT_JDOWNLOADER'];
  final skip = address == null
      ? 'Needs PEERCAT_JDOWNLOADER, the address of a disposable JDownloader'
      : null;

  test('records the local API', skip: skip, () async {
    final recorder = RecordingAdapter()..recording = true;
    final api = JdLocalTransport(
      ServerHttp(baseUri: Uri.parse(address!))
        ..dio.httpClientAdapter = recorder,
    );

    await api.call('/jd/version', const []);
    await api.call('/config/get', [
      'org.jdownloader.settings.GeneralSettings',
      null,
      'DefaultDownloadFolder',
    ]);
    await expectLater(api.call('/events/listen', [1]), throwsA(isA<JdError>()));
    await expectLater(
      api.call('/peercat/missing', const []),
      throwsA(anything),
    );

    recorder.save('local_transport');
  });
}
