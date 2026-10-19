import 'package:dio/dio.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_client.dart';
import 'package:peercat/clients/jdownloader/jdownloader_local_transport.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';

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

/// Connects, polls twice and reads the details of a package.
///
/// [client] the client under test.
/// [run] collects what each step returned and sent.
Future<void> pollScenario(JDownloaderClient client, ScenarioRun run) async {
  await run.step('connect', client.connect);
  final first = (await run.step('first poll', client.poll))!;
  await run.step('second poll', client.poll);
  await run.step(
    'running details',
    () => client.details(_item(first, 'Slow large').id),
  );
}
