import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/jdownloader/jdownloader_client.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';

import 'support/recorded_api.dart';
import 'support/scenarios.dart';

void main() {
  group('against recorded JDownloader answers', () {
    late ReplayAdapter jd;
    late ScenarioRun run;

    setUpAll(() async {
      jd = ReplayAdapter.scenario('local_poll');
      run = ScenarioRun(jd.calls);
      await pollScenario(localClient(jd), run);
    });

    Snapshot firstPoll() => run.results['first poll']! as Snapshot;
    DownloadItem item(String name) =>
        firstPoll().items.firstWhere((item) => item.name == name);
    List<HosterLink> links(DownloadItem item) =>
        (item.extras as PackageExtras).links;

    test('asks exactly what was recorded', () {
      expect(jd.unexpected, isEmpty);
      expect(jd.unused, isEmpty);
    });

    test(
      'connects and tells the core revision and what JDownloader can do',
      () {
        final info = run.results['connect']! as ServerInfo;

        expect(info.kind, ClientKind.jdownloader);
        expect(info.version, '50639');
        expect(info.route, 'http://127.0.0.1:3128');
        expect(info.capabilities, {Capability.freeSpace});
      },
    );

    test('lists every package with the state its links sum up to', () {
      expect(
        {for (final item in firstPoll().items) item.name: item.state},
        {
          'Notes archive': ItemState.extracting,
          'Finished and missing': ItemState.error,
          'Slow large': ItemState.downloading,
          'Busy host': ItemState.waitingForHost,
          'Disabled part': ItemState.stopped,
          'Duplicate': ItemState.downloading,
        },
      );
    });

    test('names the error of a package with an offline file', () {
      final package = item('Finished and missing');

      expect(package.errorText, 'File not found');
      expect(
        package.rawState,
        'FinalLinkState: OFFLINE, AvailableStatus: FALSE',
      );
      expect(
        {for (final link in links(package)) link.name: link.state},
        {
          'sample-small.bin': ItemState.finished,
          'missing-file.bin': ItemState.error,
        },
      );
    });

    test('shows the progress, speed and folder of a running download', () {
      final slow = item('Slow large');
      final link = links(slow).single;

      expect(slow.sizeBytes, 31457280);
      expect(slow.progress, inExclusiveRange(0, 1));
      expect(slow.downloadRate, greaterThan(0));
      expect(slow.eta, isNotNull);
      expect(slow.savePath, '/output/Slow large');
      expect(link.host, 'http links');
      expect(link.statusText, 'Download');
    });

    test(
      'counts down the wait for a busy host from the time of the answer',
      () {
        final link = links(item('Busy host')).single;

        expect(link.waitUntil, isNotNull);
        expect(link.waitUntil!.isAfter(replayTime), isTrue);
        expect(link.statusText, '503-Service Unavailable');
      },
    );

    test('reports the speed, the state and the free space of the server', () {
      final stats = firstPoll().stats;

      expect(stats.downloadsState, DownloadsState.running);
      expect(stats.downloadRate, greaterThan(0));
      expect(stats.downloadLimit, isNull);
      expect(stats.freeBytes, greaterThan(0));
    });

    test('fetches again only the links of packages that may have changed', () {
      final linkQueries = [
        for (final call in run.calls['second poll']!)
          if (call.path == '/downloadsV2/queryLinks')
            (call.params.single! as Map)['packageUUIDs'],
      ];
      final second = run.results['second poll']! as Snapshot;

      expect(linkQueries, [
        [
          int.parse(item('Slow large').id.nativeId),
          int.parse(item('Duplicate').id.nativeId),
        ],
      ]);
      expect(
        [for (final item in second.items) links(item).length],
        [for (final item in firstPoll().items) links(item).length],
      );
    });

    test('details tell the state and the address of each link', () {
      final details = run.results['running details']! as PackageDetails;

      expect(details.item.state, ItemState.downloading);
      expect(
        links(details.item).single.url,
        '$filesServer/slow/sample-large.bin',
      );
    });
  });

  group('with a fake transport', () {
    test('polls without free space when JDownloader cannot tell', () async {
      final device = _FakeTransport(
        reachesDevice: true,
        answer: (path, _) async => switch (path) {
          '/jd/getCoreRevision' => 50639,
          '/config/get' => '/output',
          '/system/getStorageInfos' => throw const JdError('FILE_NOT_FOUND'),
          '/toolbar/getStatus' => <String, Object?>{},
          _ when path.endsWith('/queryPackages') => <Object?>[],
          _ => 1,
        },
      );
      final client = JDownloaderClient('desk', device);

      await client.connect();
      final snapshot = await client.poll();

      expect(snapshot.items, isEmpty);
      expect(snapshot.stats.freeBytes, isNull);
    });
  });
}

final class _FakeTransport implements JdTransport {
  new({required this.reachesDevice, required this._answer});

  final Future<Object?> Function(String path, List<Object?> params) _answer;

  @override
  final bool reachesDevice;

  @override
  String get route => 'fake';

  @override
  Future<Object?> call(
    String path,
    List<Object?> params, {
    Duration? timeout,
    CancelToken? cancelToken,
  }) => _answer(path, params);

  @override
  Future<void> close() async {}
}
