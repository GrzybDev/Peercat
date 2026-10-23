// Records the fixtures from a disposable JDownloader whose local API is on
// and which reaches the invented files at http://peercat-jd-files:8000:
// PEERCAT_JDOWNLOADER=http://127.0.0.1:13128 flutter test <this file>
// Preparing deletes everything in that JDownloader's lists and folders.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_local_transport.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';

import 'support/recorded_api.dart';
import 'support/scenarios.dart';

const _general = 'org.jdownloader.settings.GeneralSettings';

void main() {
  final address = Platform.environment['PEERCAT_JDOWNLOADER'];
  final skip = address == null
      ? 'Needs PEERCAT_JDOWNLOADER, the address of a disposable JDownloader'
      : null;

  JdLocalTransport api(RecordingAdapter recorder) => JdLocalTransport(
    ServerHttp(baseUri: Uri.parse(address!))..dio.httpClientAdapter = recorder,
  );

  test('records the local API', skip: skip, () async {
    final recorder = RecordingAdapter()..recording = true;
    final local = api(recorder);

    await local.call('/jd/version', const []);
    await local.call('/config/get', [_general, null, 'DefaultDownloadFolder']);
    await expectLater(
      local.call('/events/listen', [1]),
      throwsA(isA<JdError>()),
    );
    await expectLater(
      local.call('/peercat/missing', const []),
      throwsA(anything),
    );

    recorder.save('local_transport');
  });

  test(
    'records the client scenarios',
    skip: skip,
    timeout: const Timeout(Duration(minutes: 10)),
    () async {
      final recorder = RecordingAdapter();
      await _prepare(api(recorder));
      recorder.recording = true;

      await pollScenario(
        localClient(recorder, address: address!),
        ScenarioRun(),
      );
      recorder.save('local_poll');
      await commandsScenario(
        localClient(recorder, address: address),
        ScenarioRun(),
      );
      recorder.save('local_commands');
      await eventsScenario(
        localClient(recorder, address: address),
        ScenarioRun(),
      );
      await Future<void>.delayed(const Duration(seconds: 1));
      recorder.save('local_events');
    },
  );

  test('records the link checks', skip: skip, () async {
    final recorder = RecordingAdapter()..recording = true;

    await checkScenario(
      localClient(recorder, address: address!),
      ScenarioRun(),
    );

    recorder.save('local_check');
  });

  test('records the settings', skip: skip, () async {
    final recorder = RecordingAdapter()..recording = true;

    await settingsScenario(
      localClient(recorder, address: address!),
      ScenarioRun(),
    );

    recorder.save('local_settings');
  });
}

Future<void> _prepare(JdTransport api) async {
  Future<Object?> call(String path, [List<Object?> params = const []]) =>
      api.call(path, params);
  Future<List<Map<String, Object?>>> query(String path, Object query) async => [
    ...(await call(path, [query]))! as List,
  ].cast();
  Future<void> until(String what, Future<bool> Function() done) async {
    for (var second = 0; second < 180; second++) {
      if (await done()) return;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    throw StateError('JDownloader did not get to: $what');
  }

  Future<void> add(
    String name,
    List<String> paths, {
    String? folder,
    bool autostart = true,
  }) => call('/linkgrabberv2/addLinks', [
    {
      'links': [for (final path in paths) '$filesServer$path'].join('\n'),
      'packageName': name,
      'destinationFolder': folder ?? '/output/$name',
      'overwritePackagizerRules': true,
      'autostart': autostart,
    },
  ]);
  Future<int> package(String api, String name) async =>
      (await query(
            '$api/queryPackages',
            {},
          )).firstWhere((package) => package['name'] == name)['uuid']!
          as int;
  Future<String?> status(String name, String key) async {
    final links = await query('/downloadsV2/queryLinks', {
      'advancedStatus': true,
    });
    final status = links.firstWhere(
      (link) => link['name'] == name,
      orElse: () => {},
    )['advancedStatus'];
    final entry = status is Map ? status[key] : null;
    return entry is Map ? entry['id'] as String? : null;
  }

  for (final dialog in [...((await call('/dialogs/list'))! as List).reversed]) {
    await call('/dialogs/answer', [
      dialog,
      {'closereason': 'CANCEL'},
    ]);
  }
  await call('/downloadcontroller/stop');
  await call('/downloadsV2/cleanup', [
    <int>[],
    <int>[],
    'DELETE_ALL',
    'REMOVE_LINKS_AND_DELETE_FILES',
    'ALL',
  ]);
  await call('/linkgrabberv2/clearList');
  await call('/config/set', [
    _general,
    null,
    'DownloadSpeedLimitEnabled',
    false,
  ]);
  await call('/config/set', [
    _general,
    null,
    'IfFileExistsAction',
    'ASK_FOR_EACH_FILE',
  ]);

  // Confirmed by hand, as automatic confirmation leaves offline links behind.
  await add('Finished and missing', [
    '/files/sample-small.bin',
    '/gone/missing-file.bin',
  ], autostart: false);
  await add('Notes archive', ['/files/peercat-notes.zip'], autostart: false);
  await add('Busy host', ['/busy/sample-medium.bin'], autostart: false);
  await add('Slow large', ['/slow/sample-large.bin'], autostart: false);
  await until(
    'the collected packages',
    () async =>
        await call('/linkgrabberv2/isCollecting') == false &&
        (await query('/linkgrabberv2/queryPackages', {})).length == 4,
  );
  await call('/linkgrabberv2/moveToDownloadlist', [
    <int>[],
    [
      for (final package in await query('/linkgrabberv2/queryPackages', {}))
        package['uuid'],
    ],
  ]);
  await call('/downloadcontroller/start');
  // Files unpacked by an earlier recording make the unpacking ask whether
  // to overwrite them, which is worth recording too.
  await until(
    'finished, offline, unpacking, waiting and running links',
    () async =>
        await status('sample-small.bin', 'FinalLinkState') == 'FINISHED' &&
        await status('missing-file.bin', 'FinalLinkState') == 'OFFLINE' &&
        (await status('peercat-notes.zip', 'ExtractionStatus') ==
                'SUCCESSFUL' ||
            await status('peercat-notes.zip', 'PluginProgress') ==
                'EXTRACTION') &&
        await status('sample-medium.bin', 'ConditionalSkipReason') != null &&
        await status('sample-large.bin', 'PluginProgress') == 'DOWNLOAD',
  );

  await add('Disabled part', ['/files/sample-medium.bin'], autostart: false);
  await until(
    'the collected disabled part',
    () async =>
        await call('/linkgrabberv2/isCollecting') == false &&
        (await query('/linkgrabberv2/queryPackages', {})).isNotEmpty,
  );
  final disabled = await package('/linkgrabberv2', 'Disabled part');
  await call('/linkgrabberv2/setEnabled', [
    false,
    <int>[],
    [disabled],
  ]);
  await call('/linkgrabberv2/moveToDownloadlist', [
    <int>[],
    [disabled],
  ]);

  final container = base64.encode(
    File('test/fixtures/jdownloader/samples.meta4').readAsBytesSync(),
  );
  await call('/linkgrabberv2/addContainer', [
    'meta4',
    'data:application/meta4;base64,$container',
  ]);
  await until(
    'the collected container',
    () async =>
        await call('/linkgrabberv2/isCollecting') == false &&
        (await query('/linkgrabberv2/queryPackages', {})).length == 2,
  );

  // Left waiting for a start: a link to download, one switched off whose
  // busy host leaves it unchecked, and one whose file is gone.
  await add('Not started', [
    '/files/peercat-notes.zip?part=2',
    '/busy/sample-small.bin',
    '/gone/missing-part.bin',
  ], autostart: false);
  await until(
    'the package waiting for a start',
    () async =>
        await call('/linkgrabberv2/isCollecting') == false &&
        (await query('/linkgrabberv2/queryPackages', {})).length == 3,
  );
  final waiting = await query('/linkgrabberv2/queryLinks', {
    'packageUUIDs': [await package('/linkgrabberv2', 'Not started')],
  });
  await call('/linkgrabberv2/setEnabled', [
    false,
    [
      for (final link in waiting)
        if (link['name'] == 'sample-small.bin') link['uuid'],
    ],
    <int>[],
  ]);

  final notes = await package('/downloadsV2', 'Notes archive');
  final archives = await call('/extraction/getArchiveInfo', [
    <int>[],
    [notes],
  ]);
  await call('/extraction/setArchiveSettings', [
    ((archives! as List).single as Map)['archiveId'],
    {'finalPassword': 'whiskers-in-boots'},
  ]);

  await add('Duplicate', [
    '/slow/sample-small.bin',
  ], folder: '/output/Finished and missing');
  final dialogs = ((await call('/dialogs/list'))! as List).length;
  await until(
    'the dialog about the existing file',
    () async => ((await call('/dialogs/list'))! as List).length > dialogs,
  );
}
