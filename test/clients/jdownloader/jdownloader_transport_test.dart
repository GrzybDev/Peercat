import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';

void main() {
  test('tells the methods that only read from those that change', () {
    const reads = [
      '/jd/version',
      '/jd/getCoreRevision',
      '/device/ping',
      '/device/getDirectConnectionInfos',
      '/toolbar/getStatus',
      '/config/get',
      '/config/listEnum',
      '/captcha/list',
      '/dialogs/getTypeInfo',
      '/downloadsV2/getStructureChangeCounter',
      '/downloadsV2/queryPackages',
      '/linkgrabberv2/queryLinks',
      '/linkgrabberv2/isCollecting',
    ];
    const changes = [
      '/events/listen',
      '/events/subscribe',
      '/config/set',
      '/captcha/solve',
      '/captcha/keepAlive',
      '/dialogs/answer',
      '/downloadcontroller/start',
      '/downloadsV2/forceDownload',
      '/downloadsV2/removeLinks',
      '/linkgrabberv2/addLinks',
      '/linkgrabberv2/moveToDownloadlist',
      '/system/restartJD',
    ];

    expect(reads.where(readsOnly), reads);
    expect(changes.where(readsOnly), isEmpty);
  });
}
