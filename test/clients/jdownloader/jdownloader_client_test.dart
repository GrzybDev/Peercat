import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_client.dart';
import 'package:peercat/clients/jdownloader/jdownloader_mapping.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_secrets.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/domain/server_settings.dart';

import '../http/connection_failures.dart';
import 'support/recorded_api.dart';
import 'support/scenarios.dart';

final String _appKey = clientIdentifier(version: '1.0.0', os: 'windows');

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
        expect(
          info.capabilities,
          containsAll([
            Capability.linkGrabber,
            Capability.captchas,
            Capability.dialogs,
            Capability.globalStartStop,
            Capability.removeWithData,
          ]),
        );
        expect(
          info.capabilities,
          isNot(
            anyOf(contains(Capability.addMagnet), contains(Capability.labels)),
          ),
        );
      },
    );

    test('lists every package with the state its links sum up to, then '
        'those waiting in the link grabber as not started', () {
      expect(
        [for (final item in firstPoll().items) (item.name, item.state)],
        unorderedEquals(<(String, ItemState)>[
          ('Notes archive', .extracting),
          ('Finished and missing', .error),
          ('Slow large', .downloading),
          ('Busy host', .waitingForHost),
          ('Disabled part', .stopped),
          ('Duplicate', .downloading),
          ('sample-small', .collected),
          ('sample-medium', .collected),
          ('Not started', .collected),
        ]),
      );
      expect([
        for (final item in firstPoll().items.reversed.take(3)) item.state,
      ], everyElement(ItemState.collected));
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

    test('reports no negative speed, which JDownloader sends for a package '
        'without a connection yet', () {
      final second = run.results['second poll']! as Snapshot;

      expect([
        for (final item in [...firstPoll().items, ...second.items]) ...[
          item.downloadRate,
          for (final link in links(item)) link.downloadRate,
        ],
      ], everyElement(isNonNegative));
    });

    test('reports the speed, the state and the free space of the server', () {
      final stats = firstPoll().stats;

      expect(stats.downloadsState, DownloadsState.running);
      expect(stats.downloadRate, greaterThan(0));
      expect(stats.downloadLimit, isNull);
      expect(stats.freeBytes, greaterThan(0));
    });

    test('puts the dialogs that wait for an answer in the attention list', () {
      final dialogs = firstPoll().attention.cast<ServerDialog>();

      expect(dialogs, hasLength(2));
      final unpacking = dialogs.first;
      expect(unpacking.type, endsWith('IfFileExistsDialogInterface'));
      expect(unpacking.title, 'File exists');
      expect(unpacking.expiresAt, isNull, reason: 'it waits without a limit');
      expect(unpacking.canRemember, isTrue);
      expect(unpacking.fields.single.name, 'action');
      expect([
        for (final option in unpacking.fields.single.options) option.value,
      ], containsAll(['OVERWRITE_FILE', 'SKIP_FILE', 'AUTO_RENAME']));
      expect(
        unpacking.properties['filepath'],
        '/output/Notes archive/peercat-notes/readme.txt',
      );
      expect(
        dialogs.last.expiresAt,
        replayTime.add(const Duration(minutes: 1)),
      );
    });

    test('reads the packages, their links and the toolbar first, and '
        'between those reads asks only for the progress bundle, the '
        'structure counter, the dialogs and the running packages', () {
      List<String> paths(String step) => [
        for (final call in run.calls[step]!) call.path,
      ];
      final second = run.results['second poll']! as Snapshot;

      expect(
        paths('first poll'),
        containsAll([
          '/polling/poll',
          '/toolbar/getStatus',
          '/downloadsV2/queryPackages',
          '/downloadsV2/queryLinks',
        ]),
      );
      expect(paths('second poll'), [
        '/polling/poll',
        '/downloadsV2/getStructureChangeCounter',
        '/dialogs/list',
        '/downloadsV2/queryPackages',
      ]);
      final running = run.calls['second poll']!.last.params.single! as Map;
      expect(
        running['packageUUIDs'],
        unorderedEquals([
          for (final item in firstPoll().items)
            if (item.state == ItemState.downloading)
              int.parse(item.id.nativeId),
        ]),
      );
      expect(
        [for (final item in second.items) links(item).length],
        [for (final item in firstPoll().items) links(item).length],
      );
      expect(
        second.items.firstWhere((item) => item.name == 'Slow large').state,
        ItemState.downloading,
      );
    });

    test('details tell the archive, its parts and its password', () {
      final details = run.results['archive details']! as PackageDetails;
      final archive = details.archives.single;

      expect(archive.name, 'peercat-notes');
      expect(archive.state, ExtractionState.running);
      expect(archive.parts, {'peercat-notes.zip': ArchivePartState.complete});
      expect(archive.password, 'whiskers-in-boots');
      expect(
        links(details.item).single.url,
        '$filesServer/files/peercat-notes.zip',
      );
    });

    test('details of a package without archives', () {
      final details = run.results['running details']! as PackageDetails;

      expect(details.archives, isEmpty);
      expect(details.item.state, ItemState.downloading);
      expect(
        links(details.item).single.url,
        '$filesServer/slow/sample-large.bin',
      );
    });

    test('shows a package waiting for a start with whether each file is '
        'there and which links are switched off, without progress', () {
      final waiting = item('Not started');
      final details = run.results['collected details']! as PackageDetails;

      expect(waiting.id.nativeId, startsWith(linkGrabberPrefix));
      expect(waiting.progress, isNull);
      expect(waiting.doneBytes, isNull);
      expect(waiting.sizeBytes, 20292, reason: 'the size of enabled links');
      expect(waiting.savePath, '/output/Not started');
      expect(
        [
          for (final link in links(waiting))
            (link.name, link.state, link.availability),
        ],
        <(String, ItemState, LinkAvailability)>[
          ('missing-part.bin', .collected, .offline),
          ('peercat-notes.zip', .collected, .online),
          ('sample-small.bin', .stopped, .unknown),
        ],
      );
      expect(
        (waiting.extras as PackageExtras).checking,
        isFalse,
        reason: 'the unknown link waits for a busy host, unchecked',
      );
      expect(details.item.state, ItemState.collected);
      expect(details.archives, isEmpty);
      expect(
        links(details.item).map((link) => link.url),
        everyElement(startsWith('$filesServer/')),
      );
    });
  });

  group('commands against recorded JDownloader answers', () {
    late ReplayAdapter jd;
    late ScenarioRun run;

    setUpAll(() async {
      jd = ReplayAdapter.scenario('local_commands');
      run = ScenarioRun(jd.calls);
      await commandsScenario(localClient(jd), run);
    });

    Snapshot before() => run.results['poll']! as Snapshot;
    int uuid(String name) => int.parse(
      before().items.firstWhere((item) => item.name == name).id.nativeId,
    );
    List<List<Object?>> sent(String step) => [
      for (final call in run.calls[step]!) [call.path, ...call.params],
    ];

    test('asks exactly what was recorded and JDownloader accepted', () {
      expect(jd.unexpected, isEmpty);
      expect(jd.unused, isEmpty);
    });

    test('answers the newest dialog with the chosen action', () {
      final newest = before().attention.cast<ServerDialog>().last;

      expect(sent('answer dialog'), [
        [
          '/dialogs/answer',
          int.parse(newest.id.nativeId),
          {
            'action': 'SKIP_FILE',
            'closereason': 'OK',
            'dontshowagainselected': false,
          },
        ],
      ]);
    });

    test('stops a package by disabling its links', () {
      expect(sent('stop'), [
        [
          '/downloadsV2/setEnabled',
          false,
          <int>[],
          [uuid('Slow large')],
        ],
      ]);
    });

    test(
      'starts a package by enabling and resuming it, forcing on request',
      () {
        final package = [uuid('Slow large')];

        expect(sent('start forced'), [
          ['/downloadsV2/setEnabled', true, <int>[], package],
          ['/downloadsV2/resumeLinks', <int>[], package],
          ['/downloadsV2/forceDownload', <int>[], package],
        ]);
      },
    );

    test('moves packages, keeping their order, after another one', () {
      final top = sent('move to top');
      final down = sent('move down');
      final pair = [
        for (final item in before().items)
          if (item.name == 'Slow large' || item.name == 'Busy host')
            int.parse(item.id.nativeId),
      ];

      expect(top.last, [
        '/downloadsV2/movePackages',
        [uuid('Notes archive')],
        -1,
      ]);
      // At the top, the archive is followed by the first of the others.
      final next = before().items.firstWhere(
        (item) => item.name != 'Notes archive',
      );
      expect(down.last, [
        '/downloadsV2/movePackages',
        [uuid('Notes archive')],
        uuid(next.name),
      ]);
      expect(sent('move to bottom').last, [
        '/downloadsV2/movePackages',
        pair,
        uuid('Duplicate'),
      ]);
      expect(sent('move up').last, [
        '/downloadsV2/movePackages',
        pair,
        uuid('Disabled part'),
      ]);
    });

    test('changes single links by their ids', () {
      final missing =
          (before().items
                      .firstWhere((item) => item.name == 'Finished and missing')
                      .extras
                  as PackageExtras)
              .links
              .firstWhere((link) => link.state == .error);
      final id = int.parse(missing.id.nativeId);

      expect(sent('reset link'), [
        [
          '/downloadsV2/resetLinks',
          [id],
          <int>[],
        ],
      ]);
      expect(sent('disable link'), [
        [
          '/downloadsV2/setEnabled',
          false,
          [id],
          <int>[],
        ],
      ]);
      expect(sent('link priority').single, containsAll(['HIGHEST']));
      expect(sent('force link').single.first, '/downloadsV2/forceDownload');
    });

    test('renames and moves a package', () {
      final notes = [uuid('Notes archive')];

      expect(sent('rename'), [
        ['/downloadsV2/renamePackage', notes.single, 'Notes archive (renamed)'],
      ]);
      expect(sent('move folder'), [
        ['/downloadsV2/setDownloadDirectory', '/output/Moved notes', notes],
      ]);
    });

    test('limits the speed through the settings and lifts the limit', () {
      const general = 'org.jdownloader.settings.GeneralSettings';

      expect(sent('limit speed'), [
        ['/config/set', general, null, 'DownloadSpeedLimit', 512000],
        ['/config/set', general, null, 'DownloadSpeedLimitEnabled', true],
      ]);
      expect(sent('unlimit speed'), [
        ['/config/set', general, null, 'DownloadSpeedLimitEnabled', false],
      ]);
    });

    test('ends a pause when starting all downloads', () {
      expect(sent('pause all'), [
        ['/downloadcontroller/pause', true],
      ]);
      expect(sent('start all'), [
        ['/downloadcontroller/pause', false],
        ['/downloadcontroller/start'],
      ]);
    });

    test('refuses what JDownloader cannot do without asking it', () {
      expect(
        run.results['verify'],
        isA<Unsupported>().having((e) => e.capability, 'of', Capability.verify),
      );
      expect(run.calls['verify'], isEmpty);
      expect(
        run.results['add magnet'],
        isA<Unsupported>().having(
          (e) => e.capability,
          'of',
          Capability.addMagnet,
        ),
      );
      expect(run.calls['add magnet'], isEmpty);
    });

    test('changes packages waiting for a start with the methods of the link '
        'grabber and reads it again after them', () {
      int id(ItemId item) =>
          int.parse(item.nativeId.substring(linkGrabberPrefix.length));
      final container = before().items.firstWhere(
        (item) => item.name == 'sample-small',
      );
      final changed =
          run.results['poll after the grabber changes']! as Snapshot;

      expect(sent('grabber folder'), [
        [
          '/linkgrabberv2/setDownloadDirectory',
          '/output/From container',
          [id(container.id)],
        ],
      ]);
      expect(sent('grabber rename'), [
        ['/linkgrabberv2/renamePackage', id(container.id), 'Container samples'],
      ]);
      final link = id((container.extras as PackageExtras).links.single.id);
      expect(sent('grabber uncheck'), [
        [
          '/linkgrabberv2/setEnabled',
          false,
          [link],
          <int>[],
        ],
      ]);
      final [query, priority] = sent('grabber priority');
      expect(query, [
        '/linkgrabberv2/queryLinks',
        containsPair('packageUUIDs', [id(container.id)]),
      ]);
      expect(priority, [
        '/linkgrabberv2/setPriority',
        'HIGH',
        [link],
        [id(container.id)],
      ], reason: 'the package alone would leave its links as they were');
      final renamed = changed.items.firstWhere((i) => i.id == container.id);
      expect(renamed.name, 'Container samples');
      expect(renamed.savePath, '/output/From container');
      expect((renamed.extras as PackageExtras).priority, HosterPriority.high);
      expect(
        (renamed.extras as PackageExtras).links.single.priority,
        HosterPriority.high,
      );
      expect(
        [
          for (final call in run.calls['poll after the grabber changes']!)
            if (call.path == '/linkgrabberv2/queryLinks') call.params.single,
        ],
        [
          containsPair('packageUUIDs', [id(container.id)]),
        ],
        reason: 'the links of the other packages stayed as they were',
      );
    });

    test('starts packages waiting for a start by moving every link that may '
        'download, switched off or not, and leaves those whose file is '
        'gone', () {
      int id(ItemId item) =>
          int.parse(item.nativeId.substring(linkGrabberPrefix.length));
      final waiting = before().items.firstWhere((i) => i.name == 'Not started');
      final after = run.results['poll after']! as Snapshot;
      final [read, move] = sent('grabber start');

      expect(read.first, '/linkgrabberv2/queryLinks');
      expect(
        read[1],
        containsPair('packageUUIDs', [
          for (final item in before().items)
            if (item.state == .collected) id(item.id),
        ]),
        reason: 'the links are read right before the move',
      );
      expect(move.first, '/linkgrabberv2/moveToDownloadlist');
      expect(move.last, <int>[]);
      expect(move[1], hasLength(4), reason: 'two of the container, two more');
      for (final link in (waiting.extras as PackageExtras).links) {
        expect(
          (move[1]! as List).contains(id(link.id)),
          link.availability != .offline,
          reason: link.name,
        );
      }
      final left = after.items.firstWhere((item) => item.id == waiting.id);
      expect(left.state, ItemState.collected);
      expect(
        (left.extras as PackageExtras).links.single.name,
        'missing-part.bin',
      );
      final started = after.items.firstWhere(
        (item) => item.name == 'Not started' && item.id != waiting.id,
      );
      expect(
        {
          for (final link in (started.extras as PackageExtras).links)
            link.name: link.enabled,
        },
        {'peercat-notes.zip': true, 'sample-small.bin': false},
      );
      expect(
        {for (final link in (started.extras as PackageExtras).links) link.id},
        {
          for (final link in (waiting.extras as PackageExtras).links)
            if (link.availability != .offline) link.startedId,
        },
        reason: 'the links tell the ids they keep in the download list',
      );
    });

    test('adds links for review with the chosen name, folder and password', () {
      expect(run.results['add links'], isA<AddResult>());
      expect(sent('add links'), [
        [
          '/linkgrabberv2/addLinks',
          {
            'links': '$filesServer/slow/sample-medium.bin',
            'packageName': 'Added by Peercat',
            'destinationFolder': '/output/Added',
            'extractPassword': 'whiskers-in-boots',
            'overwritePackagizerRules': true,
            'autostart': false,
            'assignJobID': true,
          },
        ],
      ]);
    });

    test('adds a container as a data URL of its kind once earlier crawls are '
        'over and, after its own, moves the packages it made to the chosen '
        'folder and the download list', () {
      const folder = '/output/From busy container';
      final content = File('test/fixtures/jdownloader/busy.meta4')
          .readAsBytesSync();
      final calls = sent('add container');
      final add = calls.indexWhere(
        (call) => call.first == '/linkgrabberv2/addContainer',
      );
      final after = run.results['poll after']! as Snapshot;

      expect(
        {for (final call in calls.take(add - 1)) call.first},
        {'/linkgrabberv2/queryLinkCrawlerJobs', '/linkgrabberv2/isCollecting'},
      );
      expect(calls.sublist(add - 1, add + 2), [
        ['/linkgrabberv2/queryPackages', <String, Object?>{}],
        [
          '/linkgrabberv2/addContainer',
          'meta4',
          'data:application/meta4;base64,${base64.encode(content)}',
        ],
        [
          '/linkgrabberv2/queryLinkCrawlerJobs',
          {'jobIds': hasLength(1)},
        ],
      ]);
      final [..., packages, directory, move] = calls;
      expect(packages, ['/linkgrabberv2/queryPackages', <String, Object?>{}]);
      expect(directory, [
        '/linkgrabberv2/setDownloadDirectory',
        folder,
        hasLength(2),
      ]);
      expect(move, [
        '/linkgrabberv2/moveToDownloadlist',
        <int>[],
        directory[2],
      ]);
      expect([
        for (final item in after.items)
          if (item.savePath == folder) item.name,
      ], hasLength(2));
    });

    test('removes with the data through cleanup and without it plainly', () {
      expect(sent('remove with data'), [
        [
          '/downloadsV2/cleanup',
          <int>[],
          [uuid('Finished and missing')],
          'DELETE_ALL',
          'REMOVE_LINKS_AND_DELETE_FILES',
          'SELECTED',
        ],
      ]);
      expect(sent('remove'), [
        [
          '/downloadsV2/removeLinks',
          <int>[],
          [uuid('Duplicate')],
        ],
      ]);
    });

    test('reports a captcha solved elsewhere with the reason', () {
      expect(
        run.results['solve gone captcha'],
        isA<ServerError>().having(
          (e) => e.message,
          'message',
          contains('NOT_AVAILABLE'),
        ),
      );
    });

    test('sees the changes in the next poll', () {
      final after = run.results['poll after']! as Snapshot;
      final names = [for (final item in after.items) item.name];

      expect(names, contains('Notes archive (renamed)'));
      expect(names, isNot(contains('Finished and missing')));
      expect(names, isNot(contains('Duplicate')));
      expect(
        after.items
            .firstWhere((item) => item.name == 'Notes archive (renamed)')
            .savePath,
        '/output/Moved notes',
      );
      expect(
        after.items
            .firstWhere((item) => item.name == 'Container samples')
            .savePath,
        '/output/From container',
      );
      expect(
        after.items.firstWhere((item) => item.name == 'Added by Peercat').state,
        ItemState.collected,
        reason: 'added without starting',
      );
      expect(after.attention, hasLength(1));
    });
  });

  test('tells of changes from the events of JDownloader', () async {
    final jd = ReplayAdapter.scenario('local_events');
    final run = ScenarioRun(jd.calls);
    final client = localClient(jd);

    final told = await eventsScenario(client, run);
    await Future<void>.delayed(Duration.zero);
    await client.close();

    expect(told, 2, reason: 'once subscribed, once for the stopped download');
    final subscribe = jd.calls.firstWhere(
      (call) => call.path == '/events/subscribe',
    );
    expect((subscribe.params.first! as List).first, r'^downloads\.');
    expect(jd.unexpected, isEmpty);
  });

  for (final (name, create) in [
    (
      'the local API',
      () => JDownloaderClient.local(
        serverId: 'desk',
        connection: JDownloaderLocalConnection(
          address: Uri.parse('http://127.0.0.1:3128'),
        ),
      ),
    ),
    (
      'My.JDownloader',
      () => JDownloaderClient.myJDownloader(
        serverId: 'desk',
        connection: const MyJDownloaderConnection(
          email: 'cat@example.org',
          deviceId: 'nas',
          deviceName: 'NAS',
        ),
        secrets: MyJDownloaderSecrets(
          email: 'cat@example.org',
          loginSecret: null,
          deviceSecret: Uint8List(32),
          sessionToken: 'a1b2c3d4',
          regainToken: 'e5f6a7b8',
          serverToken: Uint8List(32),
        ),
        appKey: _appKey,
      ),
    ),
  ]) {
    test('keeps an unused connection to $name open for 70 s, above the minute '
        'between polls in the tray', () async {
      final client = create();
      addTearDown(client.close);

      final clients = await runOffline(
        () => expectLater(client.connect(), throwsA(isA<Unreachable>())),
      );

      expect(
        {for (final http in clients) http.idleTimeout},
        {const Duration(seconds: 70)},
      );
    });
  }

  group('settings against recorded JDownloader answers', () {
    late ReplayAdapter jd;
    late ScenarioRun run;

    setUpAll(() async {
      jd = ReplayAdapter.scenario('local_settings');
      run = ScenarioRun(jd.calls);
      await settingsScenario(localClient(jd), run);
    });

    JDownloaderOptions options(String step) =>
        (run.results[step]! as JDownloaderSettings).options;

    test('asks exactly what was recorded', () {
      expect(jd.unexpected, isEmpty);
      expect(jd.unused, isEmpty);
    });

    test('reads every option with one question and the accounts with '
        'another', () {
      final before = options('settings');

      expect(run.calls['settings'], hasLength(2));
      expect(before.simultaneousDownloads, 3);
      expect(before.perHostDownloads, 0, reason: 'no limit per host');
      expect(before.speedLimited, isFalse);
      expect(before.speedLimit, 512000);
      expect(before.useAccounts, isTrue);
      expect(before.autoReconnect, isTrue);
      expect(before.clipboardMonitoring, isTrue);
      expect(before.startAfterMove, isTrue, reason: "JDownloader's default");
      expect(before.autoConfirm, isFalse);
      final settings = run.results['settings']! as JDownloaderSettings;
      expect(settings.autoConfirmDelay, const Duration(seconds: 15));
      expect(settings.accounts, isEmpty);
    });

    test('changes only the options given, each in its own settings', () {
      final changed = options('changed');
      const grabber =
          'org.jdownloader.gui.views.linkgrabber.addlinksdialog.'
          'LinkgrabberSettings';

      expect(
        [
          for (final call in run.calls['change']!)
            [call.params[0], call.params[2], call.params[3]],
        ],
        [
          [
            'org.jdownloader.settings.GeneralSettings',
            'MaxSimultaneDownloads',
            4,
          ],
          [
            'org.jdownloader.settings.GeneralSettings',
            'MaxSimultaneDownloadsPerHost',
            2,
          ],
          [
            'org.jdownloader.settings.GeneralSettings',
            'MaxDownloadsPerHostEnabled',
            true,
          ],
          [
            'org.jdownloader.settings.GeneralSettings',
            'DownloadSpeedLimit',
            1000000,
          ],
          [
            'org.jdownloader.settings.GeneralSettings',
            'DownloadSpeedLimitEnabled',
            true,
          ],
          [
            'jd.controlling.reconnect.ReconnectConfig',
            'AutoReconnectEnabled',
            false,
          ],
          [
            'org.jdownloader.settings.GraphicalUserInterfaceSettings',
            'ClipboardMonitored',
            false,
          ],
          [grabber, 'LinkgrabberAutoStartEnabled', false],
          [grabber, 'LinkgrabberAutoConfirmEnabled', true],
        ],
      );
      expect(changed.simultaneousDownloads, 4);
      expect(changed.perHostDownloads, 2);
      expect(changed.speedLimited, isTrue);
      expect(changed.speedLimit, 1000000);
      expect(changed.autoReconnect, isFalse);
      expect(changed.clipboardMonitoring, isFalse);
      expect(changed.startAfterMove, isFalse);
      expect(changed.autoConfirm, isTrue);
      expect(changed.useAccounts, isTrue);
    });

    test('lifts the limit per file host by switching it off', () {
      expect(
        [for (final call in run.calls['no host limit']!) call.params],
        [
          [
            'org.jdownloader.settings.GeneralSettings',
            null,
            'MaxDownloadsPerHostEnabled',
            false,
          ],
        ],
      );
      expect(options('unlimited').perHostDownloads, 0);
    });
  });

  group('link checks against recorded JDownloader answers', () {
    late ReplayAdapter jd;
    late ScenarioRun run;

    setUpAll(() async {
      jd = ReplayAdapter.scenario('local_check');
      run = ScenarioRun(jd.calls);
      await checkScenario(localClient(jd), run);
    });

    LinkGrabberSnapshot found(String step) =>
        run.results[step]! as LinkGrabberSnapshot;

    int numberOf(ItemId id) =>
        int.parse(id.nativeId.substring(linkGrabberPrefix.length));

    test('asks exactly what was recorded and JDownloader accepted', () {
      expect(jd.unexpected, isEmpty);
      expect(jd.unused, isEmpty);
      expect(run.results.values.whereType<Exception>(), isEmpty);
    });

    test('checks links in the link grabber without starting them and tells '
        'when the check is over', () {
      final added = run.calls['check']!.single;
      expect(added.path, '/linkgrabberv2/addLinks');
      expect(added.params.single, {
        'links': [
          '$filesServer/files/sample-small.bin',
          '$filesServer/files/peercat-gone.bin',
          '$filesServer/busy/sample-medium.bin',
        ].join('\n'),
        'autostart': false,
        'assignJobID': true,
      });
      expect(found('checked 0').collecting, isTrue);
      final done = found('checked');
      expect(done.collecting, isFalse);
      expect(done.packages.map((package) => package.name), [
        'sample-small',
        'peercat-gone',
        'sample-medium',
      ]);
      expect(
        {
          for (final link in done.packages.expand((package) => package.links))
            link.name: link.availability,
        },
        {
          'sample-small.bin': LinkAvailability.online,
          'peercat-gone.bin': LinkAvailability.offline,
          'sample-medium.bin': LinkAvailability.unknown,
        },
        reason: 'a busy host is checked again when the download starts',
      );
    });

    test('adds what the review kept: the skipped link goes, the others get '
        'the new name, the folder and the password of their archives and '
        'move to the downloads', () {
      final done = found('checked');
      final gone = done.packages[1].links.single;
      final kept = [
        numberOf(done.packages[0].links.single.id),
        numberOf(done.packages[2].links.single.id),
      ];
      final calls = {for (final call in run.calls['add']!) call.path: call};

      expect(calls['/linkgrabberv2/removeLinks']!.params, [
        [numberOf(gone.id)],
        <int>[],
      ]);
      expect(calls['/linkgrabberv2/renamePackage']!.params, [
        numberOf(done.packages[0].id),
        'Checked by Peercat',
      ]);
      expect(
        calls['/linkgrabberv2/setDownloadDirectory']!.params.first,
        '/output/Checked',
      );
      expect(calls['/extraction/getArchiveInfo']!.params, [kept, <int>[]]);
      expect(
        calls.keys,
        isNot(contains('/extraction/setArchiveSettings')),
        reason: 'no archive among the links',
      );
      expect(calls['/linkgrabberv2/moveToDownloadlist']!.params, [
        kept,
        <int>[],
      ]);
      expect(
        calls.keys,
        isNot(contains('/linkgrabberv2/abort')),
        reason: 'the check was over',
      );
      expect(
        (run.results['added']! as List<DownloadItem>).map((item) => item.name),
        unorderedEquals(['Checked by Peercat', 'sample-medium']),
      );
    });

    test('drops a check by stopping it and removing every link it found', () {
      final drop = run.calls['drop']!;
      expect(drop.first.path, '/linkgrabberv2/abort');
      expect(drop.last.path, '/linkgrabberv2/removeLinks');
      expect(drop.last.params.first, [
        numberOf(found('second checked').packages.single.links.single.id),
      ]);
      expect(found('dropped').packages, isEmpty);
      expect(found('dropped').collecting, isFalse);
    });

    test('drops a check made a moment ago by stopping it, so that none of '
        'its links arrives later', () {
      final drop = run.calls['drop at once']!;
      expect(drop.first.path, '/linkgrabberv2/abort');
      expect(drop.first.params, [
        int.parse(run.results['third check']! as String),
      ]);
      expect(found('after the drop').packages, isEmpty);
    });
  });

  group('with a fake transport', () {
    test('stays silent through the relay', () async {
      final relay = _FakeTransport(reachesDevice: false);
      final client = JDownloaderClient('desk', relay);

      final subscription = client.changes().listen(
        (_) => fail('no events through the relay'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await subscription.cancel();

      expect(relay.calls, isEmpty);
    });

    test(
      'subscribes again when JDownloader dropped the subscription',
      () async {
        var subscriptions = 0;
        var listens = 0;
        final device = _FakeTransport(
          reachesDevice: true,
          answer: (path, params) async {
            switch (path) {
              case '/events/subscribe':
                return {'subscriptionid': ++subscriptions};
              case '/events/listen':
                if (++listens == 1) throw const JdError('FILE_NOT_FOUND');
                return [
                  {'publisher': 'captchas', 'eventid': 'NEW', 'eventdata': 7},
                ];
            }
            return null;
          },
        );
        final client = JDownloaderClient('desk', device);

        final told = await client.changes().take(3).length;
        await client.close();

        expect(told, 3, reason: 'two subscriptions and the captcha');
        expect(subscriptions, 2);
        expect(
          device.calls.where((call) => call.$1 == '/events/listen').first.$2,
          [1],
        );
      },
    );

    test('stops listening when the credentials are refused', () async {
      final device = _FakeTransport(
        reachesDevice: true,
        answer: (_, _) async => throw const Unauthorized(),
      );
      final client = JDownloaderClient('desk', device);

      await expectLater(
        client.changes(),
        emitsInOrder([emitsError(isA<Unauthorized>()), emitsDone]),
      );
      expect(device.calls, hasLength(1), reason: 'neither again nor away');
    });

    group('a link grabber', () {
      const course = 1792700000010;
      const check = 1792700000500;
      const started = 1792700000600;
      const grabberQuery = '/linkgrabberv2/queryPackages';
      String linkQuery(List<int> packages) =>
          '/linkgrabberv2/queryLinks $packages';
      var numbers = <String, Object?>{'crawledPackageCount': 0};
      var checker = 'IDLE';
      var structure = -1;
      var now = DateTime.utc(2026, 10, 23, 9);
      Map<String, Object?> link(
        int uuid,
        String availability, {
        int? job,
        int package = course,
      }) => {
        'uuid': uuid,
        'packageUUID': package,
        'name': 'module-$uuid.zip',
        'host': 'cloud.example.net',
        'availability': availability,
        'bytesTotal': 1000000,
        'enabled': true,
        'jobUUID': ?job,
      };
      var links = <Map<String, Object?>>[];
      var jobs = <int>[];
      bool asked(List<Object?> params, Object? package) => switch (params) {
        [{'packageUUIDs': final List<Object?> packages}] => packages.contains(
          package,
        ),
        _ => true,
      };
      _FakeTransport device() => _FakeTransport(
        reachesDevice: true,
        answer: (path, params) async => switch (path) {
          '/jd/getCoreRevision' => 50639,
          '/config/get' => '/output',
          '/polling/poll' => [
            {
              'eventName': 'aggregatedNumbers',
              'eventData': {'data': numbers},
            },
            {
              'eventName': 'linkGrabberState',
              'eventData': {'data': checker},
            },
          ],
          '/downloadsV2/getStructureChangeCounter' =>
            params.single == structure ? -1 : structure,
          '/linkgrabberv2/queryPackages' => [
            for (final package in {
              for (final link in links) link['packageUUID'],
            })
              if (asked(params, package))
                {
                  'uuid': package,
                  'name': 'Photography course',
                  'childCount': links
                      .where((link) => link['packageUUID'] == package)
                      .length,
                  for (final (key, availability) in const [
                    ('onlineCount', 'ONLINE'),
                    ('offlineCount', 'OFFLINE'),
                    ('unknownCount', 'UNKNOWN'),
                  ])
                    key: links
                        .where(
                          (link) =>
                              link['packageUUID'] == package &&
                              link['availability'] == availability,
                        )
                        .length,
                },
          ],
          '/linkgrabberv2/queryLinks' => [
            for (final link in links)
              if (asked(params, link['packageUUID'])) link,
          ],
          '/linkgrabberv2/isCollecting' => false,
          '/linkgrabberv2/addLinks' => {'id': jobs.removeAt(0)},
          '/toolbar/getStatus' => <String, Object?>{},
          '/dialogs/list' || '/system/getStorageInfos' => <Object?>[],
          _ when path.endsWith('/queryPackages') => <Object?>[],
          _ => -1,
        },
      );
      // The link grabber's calls since the last look, with the packages
      // whose links were read.
      List<String> Function() readsOf(_FakeTransport jd) {
        var seen = 0;
        return () {
          final paths = [
            for (final (path, params) in jd.calls.skip(seen))
              if (path.startsWith('/linkgrabberv2/'))
                switch (params) {
                  [{'packageUUIDs': final List<Object?> packages}] =>
                    '$path $packages',
                  _ => path,
                },
          ];
          seen = jd.calls.length;
          return paths;
        };
      }

      setUp(() {
        numbers = {'crawledPackageCount': 0};
        checker = 'IDLE';
        structure = -1;
        now = DateTime.utc(2026, 10, 23, 9);
        links = [link(1, 'ONLINE'), link(2, 'OFFLINE')];
        jobs = [check, started];
      });

      test('is read only when its numbers change, never while it is empty or '
          'Peercat is hidden, after a command only for the packages it '
          'changed, and in full after a new connection', () async {
        final jd = device();
        final client = JDownloaderClient('desk', jd, clock: () => now);
        final reads = readsOf(jd);

        await client.connect();
        expect((await client.poll()).items, isEmpty);
        expect(reads(), isEmpty, reason: 'nothing waits');

        numbers = {'crawledPackageCount': 1, 'crawledLinksCount': 2};
        final first = await client.poll();
        expect(reads(), [
          grabberQuery,
          linkQuery([course]),
        ]);
        expect(first.items.single.state, ItemState.collected);

        await client.poll();
        expect(reads(), isEmpty, reason: 'the numbers stayed');

        numbers = {'crawledPackageCount': 2, 'crawledLinksCount': 3};
        links = [...links, link(3, 'ONLINE', package: course + 1)];
        final hidden = await client.poll(scope: .hidden);
        expect(reads(), isEmpty);
        expect(hidden.items, first.items, reason: 'the last packages stay');

        final front = await client.poll();
        expect(reads(), [
          grabberQuery,
          linkQuery([course + 1]),
        ], reason: 'the first package did not change');
        final [renamed, other] = front.items;

        await client.execute(RenameItem(renamed.id, 'Course'));
        reads();
        await client.poll();
        expect(reads(), [
          grabberQuery,
          linkQuery([course]),
        ], reason: 'a rename leaves the numbers as they were');

        await client.execute(
          SetLinksEnabled([
            (other.extras as PackageExtras).links.single.id,
          ], enabled: false),
        );
        reads();
        await client.poll();
        expect(reads(), [
          grabberQuery,
          linkQuery([course + 1]),
        ], reason: 'the package of the link');

        await client.connect();
        await client.poll();
        expect(reads(), [
          grabberQuery,
          linkQuery([course, course + 1]),
        ], reason: 'anything may have changed while it was away');

        numbers = {'crawledPackageCount': 0};
        expect((await client.poll()).items, isEmpty);
        expect(reads(), isEmpty);
      });

      test('while JDownloader checks links it is read at most every 15 s and '
          'only when its numbers changed, and at once when the check ends or '
          'nothing is left to check', () async {
        final jd = device();
        final client = JDownloaderClient('desk', jd, clock: () => now);
        final reads = readsOf(jd);
        Future<(Snapshot, List<String>)> pollAfter(Duration wait) async {
          now = now.add(wait);
          final snapshot = await client.poll();
          return (snapshot, reads());
        }

        bool checking(Snapshot snapshot) =>
            (snapshot.items.single.extras as PackageExtras).checking;

        await client.connect();
        checker = 'RUNNING';
        links = [link(1, 'UNKNOWN'), link(2, 'UNKNOWN')];
        numbers = {
          'crawledPackageCount': 1,
          'crawledLinksCount': 2,
          'crawledStatusUnknown': 2,
        };
        final (begun, first) = await pollAfter(Duration.zero);
        expect(first, [
          grabberQuery,
          '/linkgrabberv2/isCollecting',
          linkQuery([course]),
        ]);
        expect(checking(begun), isTrue);

        links = [link(1, 'ONLINE'), link(2, 'UNKNOWN')];
        numbers = {
          ...numbers,
          'crawledStatusOnline': 1,
          'crawledStatusUnknown': 1,
        };
        expect((await pollAfter(const Duration(seconds: 5))).$2, isEmpty);
        expect((await pollAfter(const Duration(seconds: 5))).$2, isEmpty);
        expect((await pollAfter(const Duration(seconds: 5))).$2, [
          grabberQuery,
          '/linkgrabberv2/isCollecting',
          linkQuery([course]),
        ], reason: '15 s after the last read');

        checker = 'IDLE';
        final (ended, read) = await pollAfter(const Duration(seconds: 5));
        expect(read, [
          grabberQuery,
          '/linkgrabberv2/isCollecting',
        ], reason: 'the check ended, though a host left a link unknown');
        expect(checking(ended), isFalse);
        expect(
          (await pollAfter(const Duration(seconds: 15))).$2,
          isEmpty,
          reason: 'the numbers stayed',
        );

        links = [link(1, 'ONLINE'), link(2, 'OFFLINE')];
        numbers = {
          ...numbers,
          'crawledStatusOffline': 1,
          'crawledStatusUnknown': 0,
        };
        final (over, last) = await pollAfter(const Duration(seconds: 5));
        expect(last, [
          grabberQuery,
          linkQuery([course]),
        ], reason: 'nothing is left to check');
        expect(checking(over), isFalse);
        expect((await pollAfter(const Duration(seconds: 5))).$2, isEmpty);
      });

      test("leaves out Peercat's own check until the review ends, and an add "
          'that asked to start until JDownloader could move it', () async {
        final jd = device();
        final client = JDownloaderClient('desk', jd, clock: () => now);
        await client.connect();
        await client.checkLinks([Uri.parse('https://cloud.example.net/f/4')]);
        links = [...links, link(4, 'ONLINE', job: check)];
        numbers = {'crawledPackageCount': 1, 'crawledLinksCount': 3};

        List<String> shown(Snapshot snapshot) => [
          for (final item in snapshot.items)
            for (final link in (item.extras as PackageExtras).links) link.name,
        ];
        expect(shown(await client.poll()), ['module-1.zip', 'module-2.zip']);

        links = [link(4, 'ONLINE', job: check)];
        numbers = {'crawledPackageCount': 1, 'crawledLinksCount': 1};
        expect(
          (await client.poll()).items,
          isEmpty,
          reason: 'a package of the check alone does not show',
        );

        await client.dropCheck('$check');
        expect(shown(await client.poll()), ['module-4.zip']);

        await client.add(
          AddLinks([Uri.parse('https://cloud.example.net/f/5')]),
        );
        links = [link(5, 'ONLINE', job: started, package: course + 1)];
        numbers = {'crawledPackageCount': 1, 'crawledLinksCount': 2};
        expect((await client.poll()).items, isEmpty);
        now = now.add(const Duration(minutes: 2));
        expect(shown(await client.poll()), [
          'module-5.zip',
        ], reason: 'what JDownloader left behind shows in the end');
      });

      test('starts the links that may download as they are right before the '
          'move, also from a new client whose first poll was hidden, refuses '
          'a start with nothing to move, as a move of nothing starts '
          "JDownloader's queue, telling unavailable links from a package "
          'that left the link grabber, and pauses only downloads', () async {
        final jd = device();
        final client = JDownloaderClient('desk', jd, clock: () => now);
        final reads = readsOf(jd);
        const waiting = ItemId('desk', '$linkGrabberPrefix$course');
        await client.connect();
        numbers = {'crawledPackageCount': 1, 'crawledLinksCount': 2};
        await client.poll(scope: .hidden);
        expect(reads(), isEmpty);

        await client.execute(StartItems([waiting]));
        expect(reads(), [
          linkQuery([course]),
          '/linkgrabberv2/moveToDownloadlist',
        ]);
        expect(jd.calls.last.$2, [
          [1],
          <int>[],
        ]);
        expect(
          jd.calls.map((call) => call.$1),
          isNot(contains(endsWith('setEnabled'))),
          reason: 'switched off links stay off',
        );

        Matcher nothingToStart({required bool gone}) =>
            throwsA(isA<NothingToStart>().having((f) => f.gone, 'gone', gone));
        links = [link(2, 'OFFLINE')];
        await expectLater(
          client.execute(StartItems([waiting])),
          nothingToStart(gone: false),
        );
        expect(reads(), [
          linkQuery([course]),
        ]);

        await client.checkLinks([Uri.parse('https://cloud.example.net/f/4')]);
        reads();
        for (final left in [
          <Map<String, Object?>>[],
          [link(4, 'ONLINE', job: check)],
        ]) {
          links = left;
          await expectLater(
            client.execute(StartItems([waiting])),
            nothingToStart(gone: true),
          );
          expect(reads(), [
            linkQuery([course]),
          ]);
        }

        await client.execute(StopItems([waiting, const ItemId('desk', '42')]));
        expect(reads(), isEmpty);
        expect(jd.calls.last.$1, '/downloadsV2/setEnabled');
        expect(jd.calls.last.$2, [
          false,
          <int>[],
          [42],
        ]);
      });

      test('after a restart of JDownloader shows its packages under their new '
          'ids, which the numbers do not tell', () async {
        final jd = device();
        final client = JDownloaderClient('desk', jd, clock: () => now);
        final reads = readsOf(jd);
        await client.connect();
        structure = 1792700090000;
        await client.poll();
        expect(reads(), isEmpty, reason: 'nothing waits');

        numbers = {'crawledPackageCount': 1, 'crawledLinksCount': 2};
        final before = (await client.poll()).items.single;
        await client.poll();
        reads();

        structure = 1792700099000;
        links = [
          link(11, 'ONLINE', package: course + 5),
          link(12, 'OFFLINE', package: course + 5),
        ];
        final after = (await client.poll()).items.single;
        expect(reads(), [
          grabberQuery,
          linkQuery([course + 5]),
        ]);
        expect(after.id, isNot(before.id));
        expect(after.id.nativeId, '$linkGrabberPrefix${course + 5}');
        expect(
          [for (final link in (after.extras as PackageExtras).links) link.id],
          [
            const ItemId('desk', '${linkGrabberPrefix}11'),
            const ItemId('desk', '${linkGrabberPrefix}12'),
          ],
        );
      });
    });

    test('polls without free space when JDownloader cannot tell', () async {
      final device = _FakeTransport(
        reachesDevice: true,
        answer: (path, _) async => switch (path) {
          '/jd/getCoreRevision' => 50639,
          '/config/get' => '/output',
          '/system/getStorageInfos' => throw const JdError('FILE_NOT_FOUND'),
          '/toolbar/getStatus' => <String, Object?>{},
          '/captcha/list' || '/dialogs/list' => <Object?>[],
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

    test('shows a running package at the figure JDownloader gives it, also '
        'between the reads of the list, with mirrors and when a part ends and '
        'the next one starts', () async {
      const package = 1792600000100;
      const parts = [1792600000101, 1792600000102, 1792600000103];
      const mirror = 1792600000104;
      const sizes = [550000000, 300000000, 150000000];
      const total = 1000000000;
      const speed = 400000;
      var now = DateTime.utc(2026, 10, 22, 21);
      final loaded = [550000000, 296000000, 0];
      const mirrorLoaded = 140000000;
      var active = 1;
      // JDownloader counts each file once, at its furthest mirror.
      int done() =>
          loaded[0] +
          loaded[1] +
          (loaded[2] > mirrorLoaded ? loaded[2] : mirrorLoaded);
      int eta() => (total - done()) ~/ speed;
      Map<String, Object?> link(int index) => {
        'packageUUID': package,
        'uuid': parts[index],
        'name': 'copperwing.part${index + 1}.rar',
        'host': 'cloud.example.net',
        'enabled': true,
        'bytesTotal': sizes[index],
        'bytesLoaded': loaded[index],
        if (loaded[index] == sizes[index]) ...{
          'finished': true,
          'finishedDate': 1792590000000,
          'status': 'Finished',
          'advancedStatus': {
            'FinalLinkState': {'label': 'Finished', 'id': 'FINISHED'},
          },
        } else if (index == active) ...{
          'running': true,
          'speed': speed,
          'status': 'Download',
          'advancedStatus': {
            'PluginProgress': {
              'current': loaded[index],
              'total': sizes[index],
              'label': 'Download',
              'id': 'DOWNLOAD',
            },
          },
        },
      };
      final device = _FakeTransport(
        reachesDevice: true,
        answer: (path, params) async => switch (path) {
          '/downloadsV2/getStructureChangeCounter' =>
            params.single == -1 ? 1792600000000 : -1,
          '/polling/poll' => [
            {
              'eventName': 'downloadProgress',
              'eventData': {
                // As JDownloader sends it: only the link transferring now,
                // "done" of the package counting its finished links and
                // "eta" of a link being its finish date.
                'data': [
                  {
                    'uuid': package,
                    'done': active,
                    'speed': speed,
                    'eta': eta(),
                    'links': [
                      {
                        'uuid': parts[active],
                        'done': loaded[active],
                        'speed': speed,
                        'eta': -1,
                      },
                    ],
                  },
                ],
              },
            },
          ],
          '/downloadsV2/queryPackages' => [
            {
              'uuid': package,
              'name': 'Copperwing',
              'running': true,
              'enabled': true,
              'bytesLoaded': done(),
              'bytesTotal': total,
              'speed': speed,
              'eta': eta(),
            },
          ],
          '/downloadsV2/queryLinks' => [
            for (var i = 0; i < 3; i++) link(i),
            {
              'packageUUID': package,
              'uuid': mirror,
              'name': 'copperwing.part3.rar',
              'host': 'mirror.example.org',
              'enabled': true,
              'bytesTotal': sizes[2],
              'bytesLoaded': mirrorLoaded,
              'status': 'Connection lost',
              'advancedStatus': {
                'FinalLinkState': {'label': 'Failed', 'id': 'FAILED'},
              },
            },
          ],
          '/toolbar/getStatus' => <String, Object?>{},
          _ => <Object?>[],
        },
      );
      final client = JDownloaderClient('desk', device, clock: () => now);

      // Polls every 5 s; the list is read at 0 s and 15 s, and the second part
      // ends just before the poll at 10 s.
      final packages = <DownloadItem>[];
      final figures = <int>[];
      ItemDetails? details;
      for (var poll = 0; poll < 5; poll++) {
        packages.add((await client.poll()).items.single);
        figures.add(done());
        if (poll == 1) details = await client.details(packages.last.id);
        now = now.add(const Duration(seconds: 5));
        loaded[active] += 5 * speed;
        if (loaded[active] >= sizes[active]) active++;
      }

      expect(figures, [986000000, 988000000, 990000000, 990000000, 990000000]);
      expect([for (final item in packages) item.doneBytes], figures);
      expect(
        [for (final item in packages) item.progress],
        [for (final bytes in figures) bytes / total],
      );
      expect(
        (details! as PackageDetails).item.doneBytes,
        packages[1].doneBytes,
        reason: 'the details and the list show the same package',
      );
      List<HosterLink> links(DownloadItem item) =>
          (item.extras as PackageExtras).links;
      expect(
        [
          for (final (poll, item) in packages.indexed)
            links(item)[poll < 2 ? 1 : 2].doneBytes,
        ],
        [296000000, 298000000, 0, 2000000, 4000000],
        reason: 'the part that transfers shows its live bytes',
      );
      expect(
        links(packages[2])[1].doneBytes,
        298000000,
        reason: 'a part that ended keeps its last bytes until the next read',
      );
      expect(
        [for (final link in links(packages.last)) link.state],
        [
          ItemState.finished,
          ItemState.finished,
          ItemState.downloading,
          ItemState.error,
        ],
      );
      expect(links(packages.last)[2].downloadRate, speed);
    });

    test('decodes the captcha image, with or without "data:"', () async {
      final png = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47]);
      for (final image in [
        'image/png;base64,${base64.encode(png)}',
        'data:image/png;base64,${base64.encode(png)}',
      ]) {
        final client = JDownloaderClient(
          'desk',
          _FakeTransport(reachesDevice: true, answer: (_, _) async => image),
        );

        expect(
          await client.captchaImage(const ItemId('desk', '1792452000001')),
          png,
        );
      }
    });

    test('solves click captchas with the point or the points', () async {
      final device = _FakeTransport(reachesDevice: true);
      final client = JDownloaderClient('desk', device);
      const captcha = ItemId('desk', '42');

      await client.execute(SolveCaptcha.points(captcha, [(x: 12, y: 34)]));
      await client.execute(
        SolveCaptcha.points(captcha, [(x: 1, y: 2), (x: 3, y: 4)]),
      );
      await client.execute(const SkipCaptcha(captcha, .host));

      expect(
        [
          for (final (path, params) in device.calls) [path, ...params],
        ],
        [
          ['/captcha/solve', 42, '{"x":12,"y":34}'],
          ['/captcha/solve', 42, '{"x":[1,3],"y":[2,4]}'],
          ['/captcha/skip', 42, 'BLOCK_HOSTER'],
        ],
      );
    });

    test('tells the free space of any folder, and nothing when JDownloader '
        'cannot', () async {
      final device = _FakeTransport(
        reachesDevice: true,
        answer: (path, params) async => switch (params) {
          ['/output/films'] => [
            {'path': '/output/films', 'size': 900, 'free': 600},
          ],
          _ => throw const JdError('FILE_NOT_FOUND'),
        },
      );
      final client = JDownloaderClient('desk', device);

      expect(await client.freeSpaceAt('/output/films'), 600);
      expect(await client.freeSpaceAt('/missing'), isNull);
      expect(device.calls.first.$1, '/system/getStorageInfos');
      expect(device.calls.first.$2, ['/output/films']);
    });

    group('a check', () {
      final links = [
        for (var i = 0; i < 40; i++)
          Uri.parse('https://cloud.example.net/f/$i/copperwing.part$i.rar'),
      ];
      List<String> paths(_FakeTransport device) => [
        for (final (path, _) in device.calls) path,
      ];
      List<Object?> paramsOf(_FakeTransport device, String path) =>
          device.calls.lastWhere((call) => call.$1 == path).$2;

      // A job that hands links over until JDownloader is done with it or it
      // is aborted, when the links on their way still arrive.
      _FakeTransport job({
        required int Function() handedOver,
        required bool Function() going,
        void Function()? onAbort,
      }) => _FakeTransport(
        reachesDevice: true,
        answer: (path, _) async {
          switch (path) {
            case '/linkgrabberv2/abort':
              onAbort?.call();
              return true;
            case '/linkgrabberv2/queryLinkCrawlerJobs':
              return [
                {'jobId': 77, 'crawlerId': 78, if (going()) 'checking': true},
              ];
            case '/linkgrabberv2/isCollecting':
              return going();
            case '/linkgrabberv2/queryLinks':
              return [
                for (var i = 0; i < handedOver(); i++)
                  {'uuid': 1000 + i, 'packageUUID': 900},
              ];
            case '/linkgrabberv2/addLinks':
              return {'id': 79};
          }
          return null;
        },
      );

      test('added while it runs is waited for as long as the review follows '
          'it, and every link it hands over is added', () {
        fakeAsync((async) {
          // One link of 40 every half second: the check takes 20 s.
          int handedOver() => min(async.elapsed.inMilliseconds ~/ 500, 40);
          final device = job(
            handedOver: handedOver,
            going: () => handedOver() < 40,
          );

          unawaited(
            JDownloaderClient(
              'desk',
              device,
            ).add(AddLinks(links, checked: const CheckedLinks('77'))),
          );
          async.elapse(const Duration(minutes: 1));

          expect(paths(device), isNot(contains('/linkgrabberv2/abort')));
          expect(
            paramsOf(device, '/linkgrabberv2/moveToDownloadlist').first,
            hasLength(40),
          );
        });
      });

      test('still going after that wait is stopped before the links are '
          'taken, so that none arrives without the choices', () {
        fakeAsync((async) {
          var aborted = false;
          Duration? abortedAt;
          final device = job(
            handedOver: () => aborted ? 3 : 2,
            going: () => !aborted,
            onAbort: () {
              aborted = true;
              abortedAt = async.elapsed;
            },
          );

          unawaited(
            JDownloaderClient('desk', device).add(
              AddLinks(
                links,
                destination: '/output/Copperwing',
                checked: const CheckedLinks('77'),
              ),
            ),
          );
          async.elapse(const Duration(minutes: 2));

          expect(paramsOf(device, '/linkgrabberv2/abort'), [77]);
          expect(abortedAt, greaterThanOrEqualTo(const Duration(seconds: 30)));
          expect(paramsOf(device, '/linkgrabberv2/setDownloadDirectory'), [
            '/output/Copperwing',
            [900],
          ]);
          expect(paramsOf(device, '/linkgrabberv2/moveToDownloadlist'), [
            [1000, 1001, 1002],
            <int>[],
          ]);
        });
      });

      test('that found nothing gives way to the plain add, whose choices '
          'reach what JDownloader finds later', () {
        fakeAsync((async) {
          // A link protector's folder waits for its captcha.
          var aborted = false;
          final device = job(
            handedOver: () => 0,
            going: () => !aborted,
            onAbort: () => aborted = true,
          );

          unawaited(
            JDownloaderClient('desk', device).add(
              AddLinks(
                links.take(1).toList(),
                destination: '/output/Copperwing',
                archivePassword: 'whiskers',
                checked: const CheckedLinks('77'),
              ),
            ),
          );
          async.elapse(const Duration(minutes: 2));

          expect(paths(device), contains('/linkgrabberv2/abort'));
          expect(paths(device).last, '/linkgrabberv2/addLinks');
          expect(paramsOf(device, '/linkgrabberv2/addLinks'), [
            {
              'links': '${links.first}',
              'destinationFolder': '/output/Copperwing',
              'extractPassword': 'whiskers',
              'overwritePackagizerRules': true,
              'autostart': true,
              'assignJobID': true,
            },
          ]);
        });
      });

      test('dropped while it runs is stopped first, and what it handed over '
          'meanwhile is removed', () {
        fakeAsync((async) {
          var aborted = false;
          final device = job(
            handedOver: () => aborted ? 1 : 0,
            going: () => !aborted,
            onAbort: () => aborted = true,
          );

          unawaited(JDownloaderClient('desk', device).dropCheck('77'));
          async.elapse(const Duration(seconds: 2));

          expect(paths(device).first, '/linkgrabberv2/abort');
          expect(paramsOf(device, '/linkgrabberv2/removeLinks'), [
            [1000],
            <int>[],
          ]);
        });
      });
    });

    test('lists premium accounts with their traffic, end and problem, and '
        'manages them by id', () async {
      final device = _FakeTransport(
        reachesDevice: true,
        answer: (path, params) async => switch (path) {
          '/config/list' => <Object?>[],
          '/accountsV2/listAccounts' => [
            {
              'uuid': 1792400000001,
              'hostname': 'cloud.example.net',
              'username': 'whiskers',
              'enabled': true,
              'valid': true,
              'validUntil': 1798675200000,
              'trafficLeft': 588000000000,
              'trafficMax': 1000000000000,
            },
            {
              'uuid': 1792400000002,
              'hostname': 'files.example.org',
              'username': 'whiskers',
              'enabled': false,
              'valid': false,
              'errorType': 'EXPIRED',
              'errorString': 'Account expired',
              'validUntil': 1791936000000,
              'trafficLeft': -1,
              'trafficMax': -1,
            },
          ],
          '/accountsV2/listPremiumHoster' => ['cloud.example.net', 7],
          _ => true,
        },
      );
      final client = JDownloaderClient('desk', device);

      final settings = await client.settings();
      final hosts = await client.accountHosts();
      await client.execute(
        const AddPremiumAccount(
          host: 'cloud.example.net',
          username: 'whiskers',
          password: 'purr',
        ),
      );
      await client.execute(
        SetAccountsEnabled(['1792400000002'], enabled: true),
      );
      await client.execute(RefreshAccounts(['1792400000002']));
      await client.execute(
        const ChangeAccountLogin(
          '1792400000002',
          username: 'whiskers2',
          password: 'purr2',
        ),
      );
      await client.execute(RemoveAccounts(['1792400000001']));
      await client.execute(const ReconnectNow());

      final [cloud, files] = settings.accounts;
      expect(cloud.id, '1792400000001');
      expect(cloud.problem, isNull);
      expect(cloud.validUntil, DateTime.utc(2026, 12, 31));
      expect(cloud.trafficLeft, 588000000000);
      expect(files.problem, AccountProblem.expired);
      expect(files.problemText, 'Account expired');
      expect(files.enabled, isFalse);
      expect(files.trafficMax, isNull, reason: 'no limit');
      expect(hosts, ['cloud.example.net']);
      expect(
        [
          for (final (path, params) in device.calls.skip(3)) [path, ...params],
        ],
        [
          ['/accountsV2/addAccount', 'cloud.example.net', 'whiskers', 'purr'],
          [
            '/accountsV2/enableAccounts',
            [1792400000002],
          ],
          [
            '/accountsV2/refreshAccounts',
            [1792400000002],
          ],
          [
            '/accountsV2/setUserNameAndPassword',
            1792400000002,
            'whiskers2',
            'purr2',
          ],
          [
            '/accountsV2/removeAccounts',
            [1792400000001],
          ],
          ['/reconnect/doReconnect'],
        ],
      );
    });
  });
}

final class _FakeTransport implements JdTransport {
  new({
    required this.reachesDevice,
    Future<Object?> Function(String path, List<Object?> params)? answer,
  }) : _answer = answer ?? ((_, _) async => true);

  final Future<Object?> Function(String path, List<Object?> params) _answer;
  final calls = <(String, List<Object?>)>[];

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
  }) {
    calls.add((path, params));
    return _answer(path, params);
  }

  @override
  Future<void> close() async {}
}
