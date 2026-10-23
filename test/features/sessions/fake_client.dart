import 'dart:async';
import 'dart:collection';

import 'package:peercat/clients/download_client.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/sessions/client_factory.dart';

/// A server whose answers the test decides: each poll returns the next
/// queued result, or the last snapshot again.
base class FakeClient implements DownloadClient {
  /// Creates the server.
  ///
  /// [serverId] the id of its profile.
  /// [kind] the program connecting reports.
  /// [capabilities] what connecting reports it can do.
  new({
    this.serverId = 'nas',
    this.kind = ClientKind.transmission,
    this.capabilities = const {
      Capability.startStop,
      Capability.remove,
      Capability.addMagnet,
      Capability.addTorrentFile,
    },
  });

  /// The id of the server's profile.
  final String serverId;

  /// The program connecting reports.
  final ClientKind kind;

  /// What connecting reports the server can do.
  final Set<Capability> capabilities;

  /// The add requests so far.
  final added = <AddRequest>[];

  /// What adding answers.
  AddResult addResult = const AddResult();

  /// The calls so far, by name.
  final calls = <String>[];

  /// The commands carried out so far.
  final commands = <ClientCommand>[];

  /// The scope of each poll so far.
  final pollScopes = <PollScope>[];

  /// What the next polls return: a [Snapshot] or a [ClientFailure].
  final results = Queue<Object>();

  /// What connecting throws, if anything.
  ClientFailure? connectFailure;

  /// The details of items, by their id on the server.
  final itemDetails = <String, ItemDetails>{};

  Snapshot _last = const Snapshot(items: [], stats: ServerStats());

  /// How many polls were sent.
  int get polls => calls.where((call) => call == 'poll').length;

  @override
  Future<ServerInfo> connect() async {
    calls.add('connect');
    if (connectFailure case final failure?) throw failure;
    return ServerInfo(
      kind: kind,
      version: '4.1.3',
      capabilities: capabilities,
      route: 'http://192.168.1.20:9091/transmission/rpc',
    );
  }

  @override
  Future<Snapshot> poll({PollScope scope = .front}) async {
    calls.add('poll');
    pollScopes.add(scope);
    if (results.isNotEmpty) {
      final result = results.removeFirst();
      if (result is ClientFailure) throw result;
      _last = result as Snapshot;
    }
    return _last;
  }

  @override
  Future<ItemDetails> details(ItemId id, {DetailsScope scope = .all}) async {
    calls.add('details');
    return itemDetails[id.nativeId] ??
        (throw ServerError('No item ${id.nativeId}'));
  }

  @override
  Future<void> execute(ClientCommand command) async {
    calls.add('execute');
    commands.add(command);
  }

  @override
  Future<AddResult> add(AddRequest request) async {
    calls.add('add');
    added.add(request);
    return addResult;
  }

  @override
  Future<void> close() async => calls.add('close');
}

/// An invented package waiting in JDownloader's link grabber for a start.
///
/// [id] its id on the server.
/// [serverId] the id of its server's profile.
/// [name] the name shown, the id when null.
/// [links] whether the file of each of its links is there.
/// [disabled] the places of the links switched off.
/// [checking] whether the server still checks its links.
DownloadItem collectedPackage(
  String id, {
  String serverId = 'computer',
  String? name,
  List<LinkAvailability> links = const [.online, .online, .online, .offline],
  Set<int> disabled = const {},
  bool checking = false,
}) => DownloadItem(
  id: ItemId(serverId, id),
  name: name ?? id,
  state: .collected,
  rawState: 'LinkGrabber: ONLINE 3, OFFLINE 1, UNKNOWN 0',
  sizeBytes: 3200000000,
  savePath: r'D:\Downloads\Course',
  extras: PackageExtras(
    hosts: const ['cloud.example.net'],
    links: [
      for (final (index, availability) in links.indexed)
        HosterLink(
          id: ItemId(serverId, '$id-$index'),
          name: 'module-$index.zip',
          state: .collected,
          rawState: '',
          host: 'cloud.example.net',
          url: 'https://cloud.example.net/f/$id/$index',
          availability: availability,
          enabled: !disabled.contains(index),
        ),
    ],
    checking: checking,
  ),
);

/// Hands out fake clients by server id.
final class FakeClientFactory implements ClientFactory {
  /// Creates the factory.
  ///
  /// [clients] the client of each server, by its id.
  new(this.clients);

  /// The client of each server, by its id.
  final Map<String, FakeClient> clients;

  /// What hears the routes of each server's latest client.
  final routeListeners = <String, RouteListener?>{};

  @override
  Future<DownloadClient> create(
    ServerProfile profile, {
    String? password,
    RouteListener? onRoute,
  }) async {
    routeListeners[profile.id] = onRoute;
    return clients[profile.id]!;
  }
}

/// A torrent item of 1 GB with the values a test cares about.
///
/// [hash] the info hash, which is also the item's id on the server.
/// [serverId] the id of the server it is on.
/// [name] the shown name; the hash when null.
/// [state] the state.
/// [progress] the share done.
/// [downloadRate] the download speed in bytes per second.
/// [uploadRate] the upload speed in bytes per second.
/// [labels] the labels.
/// [finishedAt] when it finished.
/// [errorText] the error the server reports.
/// [savePath] the folder on the server.
DownloadItem torrent(
  String hash, {
  String serverId = 'nas',
  String? name,
  ItemState state = ItemState.downloading,
  double progress = 0.5,
  int downloadRate = 0,
  int uploadRate = 0,
  Set<String> labels = const {},
  DateTime? finishedAt,
  String? errorText,
  String? savePath,
}) => DownloadItem(
  id: ItemId(serverId, hash),
  name: name ?? hash,
  state: state,
  rawState: state.name,
  progress: progress,
  sizeBytes: 1000000000,
  doneBytes: (progress * 1000000000).round(),
  downloadRate: downloadRate,
  uploadRate: uploadRate,
  labels: labels,
  finishedAt: finishedAt,
  errorText: errorText,
  savePath: savePath,
  extras: TorrentExtras(
    infoHash: hash,
    serverNumber: 1,
    status: switch (state) {
      ItemState.seeding || ItemState.finished => TorrentStatus.seeding,
      ItemState.stopped || ItemState.error => TorrentStatus.stopped,
      ItemState.queued => TorrentStatus.queuedToDownload,
      ItemState.verifying => TorrentStatus.verifying,
      _ => TorrentStatus.downloading,
    },
    trackerHost: 'tracker.example.org',
  ),
);
