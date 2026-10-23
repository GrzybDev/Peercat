import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_client.dart';
import 'package:peercat/clients/jdownloader/jdownloader_local_transport.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/domain/server_settings.dart';

import 'recorded_api.dart';

/// The server profile of the recorded JDownloader.
const serverId = 'desk';

/// The time the client believes it is while replaying.
final replayTime = DateTime.utc(2026, 10, 20, 1, 30);

/// The file server the recorded JDownloader downloaded from.
const filesServer = 'http://peercat-jd-files:8000';

/// Creates a client of the local API whose calls go through [adapter].
///
/// [adapter] replays or records the calls.
/// [address] the address of a live JDownloader, when recording.
JDownloaderClient localClient(
  HttpClientAdapter adapter, {
  String address = 'http://127.0.0.1:3128',
}) => JDownloaderClient(
  serverId,
  JdLocalTransport(
    ServerHttp(baseUri: Uri.parse(address))..dio.httpClientAdapter = adapter,
  ),
  clock: () => replayTime,
);

/// One run of a scenario: the result and the calls of each step.
final class ScenarioRun {
  /// Creates a run that records the calls of each step from the given calls
  /// of a replay, or one against a live JDownloader without them.
  new([this._calls]);

  final Calls? _calls;

  /// Whether the run replays recorded answers, which need no waiting.
  bool get replaying => _calls != null;

  /// What each step returned or threw.
  final results = <String, Object?>{};

  /// The calls of each step, when replaying.
  final calls = <String, Calls>{};

  /// Runs a step of a scenario.
  ///
  /// [name] the step's name.
  /// [action] what the step does.
  Future<T?> step<T>(String name, Future<T> Function() action) async {
    final start = _calls?.length ?? 0;
    Object? result;
    try {
      result = await action();
    } on Object catch (error) {
      result = error;
    }
    results[name] = result;
    if (_calls case final all?) calls[name] = all.sublist(start);
    return result is T ? result : null;
  }
}

DownloadItem _item(Snapshot snapshot, String name) =>
    snapshot.items.firstWhere((item) => item.name == name);

List<HosterLink> _links(DownloadItem item) =>
    (item.extras as PackageExtras).links;

/// Connects, polls twice and reads the details of two packages and of one
/// waiting in the link grabber.
///
/// [client] the client under test.
/// [run] collects what each step returned and sent.
Future<void> pollScenario(JDownloaderClient client, ScenarioRun run) async {
  await run.step('connect', client.connect);
  final first = (await run.step('first poll', client.poll))!;
  await run.step('second poll', client.poll);
  await run.step(
    'archive details',
    () => client.details(_item(first, 'Notes archive').id),
  );
  await run.step(
    'running details',
    () => client.details(_item(first, 'Slow large').id),
  );
  await run.step(
    'collected details',
    () => client.details(_item(first, 'Not started').id),
  );
}

/// Carries out every command on the packages of [pollScenario].
///
/// [client] the client under test.
/// [run] collects what each step returned and sent.
Future<void> commandsScenario(JDownloaderClient client, ScenarioRun run) async {
  final snapshot = (await run.step('poll', client.poll))!;
  final slow = _item(snapshot, 'Slow large');
  final busy = _item(snapshot, 'Busy host');
  final notes = _item(snapshot, 'Notes archive');
  final samples = _item(snapshot, 'Finished and missing');
  final duplicate = _item(snapshot, 'Duplicate');
  final missing = _links(samples).firstWhere((link) => link.state == .error);
  // JDownloader takes an answer only for the newest dialog.
  final dialog = snapshot.attention.whereType<ServerDialog>().last;

  Future<void> execute(String name, ClientCommand command) =>
      run.step(name, () => client.execute(command));

  await execute(
    'answer dialog',
    AnswerDialog(dialog.id, .ok, fields: const {'action': 'SKIP_FILE'}),
  );
  await execute('stop', StopItems([slow.id]));
  await execute('start forced', StartItems([slow.id], force: true));
  await execute('move to top', MoveInQueue([notes.id], .top));
  await execute('move down', MoveInQueue([notes.id], .down));
  await execute('move to bottom', MoveInQueue([slow.id, busy.id], .bottom));
  await execute('move up', MoveInQueue([slow.id, busy.id], .up));
  await execute('reset link', ResetLinks([missing.id]));
  await execute('disable link', SetLinksEnabled([missing.id], enabled: false));
  await execute(
    'link priority',
    SetLinksPriority([_links(busy).single.id], .highest),
  );
  await execute('force link', ForceLinks([_links(busy).single.id]));
  await execute('rename', RenameItem(notes.id, 'Notes archive (renamed)'));
  await execute(
    'move folder',
    SetLocation([notes.id], '/output/Moved notes', moveData: true),
  );
  await execute(
    'limit speed',
    const SetGlobalSpeedLimits(downloadBytesPerSecond: 512000),
  );
  await execute('unlimit speed', const SetGlobalSpeedLimits());
  await execute('pause all', const ControlDownloads(.pause));
  await execute('start all', const ControlDownloads(.start));
  await execute('verify', VerifyItems([slow.id]));

  final collected = [
    for (final item in snapshot.items)
      if (item.state == .collected) item,
  ];
  final container = collected.firstWhere((item) => item.name != 'Not started');
  await execute(
    'grabber folder',
    SetLocation([container.id], '/output/From container', moveData: false),
  );
  await execute(
    'grabber rename',
    RenameItem(container.id, 'Container samples'),
  );
  await execute(
    'grabber uncheck',
    SetLinksEnabled([_links(container).first.id], enabled: false),
  );
  await execute('grabber priority', SetPackagesPriority([container.id], .high));
  await run.step('poll after the grabber changes', client.poll);
  await execute(
    'grabber start',
    StartItems([for (final item in collected) item.id]),
  );

  await run.step(
    'add links',
    () => client.add(
      AddLinks(
        [Uri.parse('$filesServer/slow/sample-medium.bin')],
        packageName: 'Added by Peercat',
        archivePassword: 'whiskers-in-boots',
        destination: '/output/Added',
        startPaused: true,
      ),
    ),
  );
  await run.step(
    'add container',
    () => client.add(
      AddContainer(
        File('test/fixtures/jdownloader/busy.meta4').readAsBytesSync(),
        ContainerType.meta4,
        destination: '/output/From busy container',
      ),
    ),
  );
  await run.step(
    'add magnet',
    () => client.add(AddMagnet(Uri.parse('magnet:?xt=urn:btih:abc'))),
  );
  await execute(
    'remove with data',
    RemoveItems([samples.id], deleteData: true),
  );
  await execute('remove', RemoveItems([duplicate.id], deleteData: false));
  await execute(
    'solve gone captcha',
    const SolveCaptcha.text(ItemId(serverId, '1792450000000'), 'whiskers42'),
  );
  await run.step('poll after', client.poll);
}

/// Listens for changes, makes one and stops listening.
///
/// [client] the client under test.
/// [run] collects what each step returned and sent.
///
/// Returns how many times the stream told of a change.
Future<int> eventsScenario(JDownloaderClient client, ScenarioRun run) async {
  final snapshot = (await run.step('poll', client.poll))!;
  final changes = StreamIterator(client.changes());
  var told = 0;
  if (await changes.moveNext()) told++;
  final stop = run.step(
    'stop',
    () => client.execute(StopItems([_item(snapshot, 'Slow large').id])),
  );
  if (await changes.moveNext()) told++;
  await stop;
  await changes.cancel();
  return told;
}

/// Reads the settings, changes some, lifts the limit per file host and puts
/// them back as they were.
///
/// [client] the client under test.
/// [run] collects what each step returned and sent.
Future<void> settingsScenario(JDownloaderClient client, ScenarioRun run) async {
  await run.step('connect', client.connect);
  final before = await run.step('settings', client.settings);
  await run.step(
    'change',
    () => client.execute(
      const SetJDownloaderOptions(
        JDownloaderOptions(
          simultaneousDownloads: 4,
          perHostDownloads: 2,
          speedLimited: true,
          speedLimit: 1000000,
          autoReconnect: false,
          clipboardMonitoring: false,
          startAfterMove: false,
          autoConfirm: true,
        ),
      ),
    ),
  );
  await run.step('changed', client.settings);
  await run.step(
    'no host limit',
    () => client.execute(
      const SetJDownloaderOptions(JDownloaderOptions(perHostDownloads: 0)),
    ),
  );
  await run.step('unlimited', client.settings);
  await run.step(
    'restore',
    () => client.execute(SetJDownloaderOptions(before!.options)),
  );
}

/// Checks three links, adds the two that may download under a folder and a
/// new package name, removes them again with their files, drops a second
/// check once it is over and a third one at once, leaving JDownloader as it
/// was.
///
/// [client] the client under test.
/// [run] collects what each step returned and sent.
Future<void> checkScenario(JDownloaderClient client, ScenarioRun run) async {
  await run.step('connect', client.connect);
  Future<LinkGrabberSnapshot> settled(String name, String check) async {
    var found = (await run.step('$name 0', () => client.checked(check)))!;
    for (var round = 1; found.collecting && round < 20; round++) {
      if (!run.replaying) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      found = (await run.step('$name $round', () => client.checked(check)))!;
    }
    run.results[name] = found;
    return found;
  }

  final links = [
    Uri.parse('$filesServer/files/sample-small.bin'),
    Uri.parse('$filesServer/files/peercat-gone.bin'),
    Uri.parse('$filesServer/busy/sample-medium.bin'),
  ];
  final check = (await run.step('check', () => client.checkLinks(links)))!;
  final found = await settled('checked', check);
  final gone = found.packages
      .expand((package) => package.links)
      .firstWhere((link) => link.availability == .offline);
  final small = found.packages.firstWhere(
    (package) => package.links.any((link) => link.name == 'sample-small.bin'),
  );
  await run.step(
    'add',
    () => client.add(
      AddLinks(
        links,
        archivePassword: 'peercat',
        destination: '/output/Checked',
        checked: CheckedLinks(
          check,
          skipped: {gone.id},
          packageNames: {small.id: 'Checked by Peercat'},
        ),
      ),
    ),
  );
  final added = (await run.step(
    'poll',
    client.poll,
  ))!.items.where((item) => item.savePath == '/output/Checked').toList();
  run.results['added'] = added;
  await run.step(
    'remove',
    () => client.execute(
      RemoveItems([for (final item in added) item.id], deleteData: true),
    ),
  );

  final second = (await run.step(
    'second check',
    () => client.checkLinks([links.first]),
  ))!;
  await settled('second checked', second);
  await run.step('drop', () => client.dropCheck(second));
  await run.step('dropped', () => client.checked(second));

  final third = (await run.step(
    'third check',
    () => client.checkLinks(links),
  ))!;
  await run.step('drop at once', () => client.dropCheck(third));
  // Long enough for a check left going to hand its links over.
  if (!run.replaying) await Future<void>.delayed(const Duration(seconds: 3));
  await run.step('after the drop', () => client.checked(third));
}
