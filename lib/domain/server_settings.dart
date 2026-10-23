import 'package:meta/meta.dart';

/// A server's own settings, which apply to every program that uses it.
sealed class ServerSettings {
  /// Creates the settings.
  const new();
}

/// How a Transmission daemon treats encryption of peer connections.
enum Encryption {
  /// Encrypted and plain connections alike.
  allowed,

  /// Encrypted connections where the peer can.
  preferred,

  /// Encrypted connections only.
  required,
}

/// The options of a Transmission daemon.
///
/// Read from the daemon, an option its version lacks is null; given as a
/// change, only the options that are not null change. Speeds are in bytes
/// per second.
@immutable
final class const DaemonOptions({
  /// The folder that torrents added without one download to.
  final String? downloadDir,

  /// Whether unfinished files wait in a folder of their own.
  final bool? incompleteDirEnabled,

  /// The folder of unfinished files.
  final String? incompleteDir,

  /// Whether unfinished files end in `.part`.
  final bool? renamePartialFiles,

  /// Whether added torrents start at once.
  final bool? startAddedTorrents,

  /// Whether `.torrent` files from the watched folder are deleted once
  /// added.
  final bool? trashOriginalTorrentFiles,

  /// The size of the disk cache in megabytes.
  final int? cacheSizeMegabytes,

  /// Whether the download speed is limited.
  final bool? downloadLimited,

  /// The download limit, kept while it is off.
  final int? downloadLimit,

  /// Whether the upload speed is limited.
  final bool? uploadLimited,

  /// The upload limit, kept while it is off.
  final int? uploadLimit,

  /// Whether the slow mode's limits apply now.
  final bool? slowMode,

  /// The slow mode's download limit.
  final int? slowDownloadLimit,

  /// The slow mode's upload limit.
  final int? slowUploadLimit,

  /// Whether the slow mode turns itself on and off on a schedule.
  final bool? slowSchedule,

  /// When the scheduled slow mode starts, as the time after midnight.
  final Duration? slowFrom,

  /// When the scheduled slow mode ends, as the time after midnight; before
  /// [slowFrom] it ends the next day.
  final Duration? slowUntil,

  /// The days the schedule applies to, as [DateTime.weekday] numbers.
  final Set<int>? slowDays,

  /// Whether only so many torrents download at once.
  final bool? downloadQueueEnabled,

  /// How many torrents download at once.
  final int? downloadQueueSize,

  /// Whether only so many torrents seed at once.
  final bool? seedQueueEnabled,

  /// How many torrents seed at once.
  final int? seedQueueSize,

  /// Whether torrents without traffic give up their place in the queue.
  final bool? stalledQueueEnabled,

  /// How long a torrent without traffic keeps its place in the queue.
  final Duration? stalledAfter,

  /// Whether seeding stops at a share ratio.
  final bool? ratioLimited,

  /// The share ratio at which seeding stops.
  final double? ratioLimit,

  /// Whether seeding stops after a time without traffic.
  final bool? idleLimited,

  /// How long seeding goes on without traffic.
  final Duration? idleLimit,

  /// The port that peers connect to.
  final int? peerPort,

  /// Whether the daemon picks a random port when it starts.
  final bool? randomPortOnStart,

  /// Whether the daemon opens its port on the router through UPnP or
  /// NAT-PMP.
  final bool? portForwarding,

  /// How peer connections are encrypted.
  final Encryption? encryption,

  /// Whether peers tell each other about more peers.
  final bool? peerExchange,

  /// Whether peers are found through the distributed hash table.
  final bool? dht,

  /// Whether peers in the local network are found.
  final bool? localPeerDiscovery,

  /// Whether the µTP protocol is used.
  final bool? utp,

  /// The most peers connected in all.
  final int? peerLimit,

  /// The most peers connected per torrent.
  final int? peerLimitPerTorrent,

  /// Whether addresses on the blocklist are refused.
  final bool? blocklistEnabled,

  /// Where the blocklist is downloaded from.
  final String? blocklistUrl,

  /// Whether a script runs when a torrent finishes downloading.
  final bool? doneScriptEnabled,

  /// The script that runs when a torrent finishes downloading.
  final String? doneScript,

  /// Whether a script runs when a torrent is added.
  final bool? addedScriptEnabled,

  /// The script that runs when a torrent is added.
  final String? addedScript,

  /// Whether a script runs when a torrent finishes seeding.
  final bool? seedingDoneScriptEnabled,

  /// The script that runs when a torrent finishes seeding.
  final String? seedingDoneScript,

  /// The trackers added to every public torrent, one announce address per
  /// line and tiers apart by an empty line.
  final String? defaultTrackers,
}) {
  /// Creates the options.
  this;

  /// Returns these options with the options of [changes] that are not null.
  ///
  /// [changes] the options that change.
  DaemonOptions merge(DaemonOptions changes) => DaemonOptions(
    downloadDir: changes.downloadDir ?? downloadDir,
    incompleteDirEnabled: changes.incompleteDirEnabled ?? incompleteDirEnabled,
    incompleteDir: changes.incompleteDir ?? incompleteDir,
    renamePartialFiles: changes.renamePartialFiles ?? renamePartialFiles,
    startAddedTorrents: changes.startAddedTorrents ?? startAddedTorrents,
    trashOriginalTorrentFiles:
        changes.trashOriginalTorrentFiles ?? trashOriginalTorrentFiles,
    cacheSizeMegabytes: changes.cacheSizeMegabytes ?? cacheSizeMegabytes,
    downloadLimited: changes.downloadLimited ?? downloadLimited,
    downloadLimit: changes.downloadLimit ?? downloadLimit,
    uploadLimited: changes.uploadLimited ?? uploadLimited,
    uploadLimit: changes.uploadLimit ?? uploadLimit,
    slowMode: changes.slowMode ?? slowMode,
    slowDownloadLimit: changes.slowDownloadLimit ?? slowDownloadLimit,
    slowUploadLimit: changes.slowUploadLimit ?? slowUploadLimit,
    slowSchedule: changes.slowSchedule ?? slowSchedule,
    slowFrom: changes.slowFrom ?? slowFrom,
    slowUntil: changes.slowUntil ?? slowUntil,
    slowDays: changes.slowDays ?? slowDays,
    downloadQueueEnabled: changes.downloadQueueEnabled ?? downloadQueueEnabled,
    downloadQueueSize: changes.downloadQueueSize ?? downloadQueueSize,
    seedQueueEnabled: changes.seedQueueEnabled ?? seedQueueEnabled,
    seedQueueSize: changes.seedQueueSize ?? seedQueueSize,
    stalledQueueEnabled: changes.stalledQueueEnabled ?? stalledQueueEnabled,
    stalledAfter: changes.stalledAfter ?? stalledAfter,
    ratioLimited: changes.ratioLimited ?? ratioLimited,
    ratioLimit: changes.ratioLimit ?? ratioLimit,
    idleLimited: changes.idleLimited ?? idleLimited,
    idleLimit: changes.idleLimit ?? idleLimit,
    peerPort: changes.peerPort ?? peerPort,
    randomPortOnStart: changes.randomPortOnStart ?? randomPortOnStart,
    portForwarding: changes.portForwarding ?? portForwarding,
    encryption: changes.encryption ?? encryption,
    peerExchange: changes.peerExchange ?? peerExchange,
    dht: changes.dht ?? dht,
    localPeerDiscovery: changes.localPeerDiscovery ?? localPeerDiscovery,
    utp: changes.utp ?? utp,
    peerLimit: changes.peerLimit ?? peerLimit,
    peerLimitPerTorrent: changes.peerLimitPerTorrent ?? peerLimitPerTorrent,
    blocklistEnabled: changes.blocklistEnabled ?? blocklistEnabled,
    blocklistUrl: changes.blocklistUrl ?? blocklistUrl,
    doneScriptEnabled: changes.doneScriptEnabled ?? doneScriptEnabled,
    doneScript: changes.doneScript ?? doneScript,
    addedScriptEnabled: changes.addedScriptEnabled ?? addedScriptEnabled,
    addedScript: changes.addedScript ?? addedScript,
    seedingDoneScriptEnabled:
        changes.seedingDoneScriptEnabled ?? seedingDoneScriptEnabled,
    seedingDoneScript: changes.seedingDoneScript ?? seedingDoneScript,
    defaultTrackers: changes.defaultTrackers ?? defaultTrackers,
  );
}

/// A Transmission daemon's settings and what it tells about itself.
final class const DaemonSettings({
  /// The options that can be changed.
  required final DaemonOptions options,

  /// The daemon's version, such as `4.1.3`.
  required final String version,

  /// The version of the daemon's RPC protocol.
  required final String rpcVersion,

  /// Whether the daemon speaks JSON-RPC 2.0, as Transmission does from 4.1.
  required final bool jsonRpc,

  /// How many address ranges the blocklist holds.
  final int blocklistSize = 0,

  /// The folder of the daemon's own settings.
  final String? configDir,
}) extends ServerSettings {
  /// Creates the settings.
  this;

  /// Returns the settings with the options of [changes] that are not null.
  ///
  /// [changes] the options that change.
  DaemonSettings merge(DaemonOptions changes) => DaemonSettings(
    options: options.merge(changes),
    version: version,
    rpcVersion: rpcVersion,
    jsonRpc: jsonRpc,
    blocklistSize: blocklistSize,
    configDir: configDir,
  );
}

/// Whether a daemon's port answers from the internet.
enum PortCheck {
  /// Peers can connect.
  open,

  /// Peers cannot connect.
  closed,

  /// The daemon could not tell, as without that kind of address.
  unknown,
}

/// The options of a JDownloader.
///
/// Read from JDownloader every option is set; given as a change, only the
/// options that are not null change.
@immutable
final class const JDownloaderOptions({
  /// How many links download at once.
  final int? simultaneousDownloads,

  /// How many links of one file host download at once, or 0 for as many as
  /// [simultaneousDownloads].
  final int? perHostDownloads,

  /// Whether the download speed is limited.
  final bool? speedLimited,

  /// The download limit in bytes per second, kept while it is off.
  final int? speedLimit,

  /// Whether the premium accounts are used.
  final bool? useAccounts,

  /// Whether JDownloader reconnects by itself for a new address when a file
  /// host makes it wait.
  final bool? autoReconnect,

  /// Whether JDownloader picks up links copied on its computer.
  final bool? clipboardMonitoring,

  /// Whether moving links from the link grabber to the download list starts
  /// JDownloader's downloads, all of its queue, while they stand still.
  final bool? startAfterMove,

  /// Whether JDownloader moves links from the link grabber to the download
  /// list by itself a while after the last one arrived.
  final bool? autoConfirm,
}) {
  /// Creates the options.
  this;

  /// Returns these options with the options of [changes] that are not null.
  ///
  /// [changes] the options that change.
  JDownloaderOptions merge(JDownloaderOptions changes) => JDownloaderOptions(
    simultaneousDownloads:
        changes.simultaneousDownloads ?? simultaneousDownloads,
    perHostDownloads: changes.perHostDownloads ?? perHostDownloads,
    speedLimited: changes.speedLimited ?? speedLimited,
    speedLimit: changes.speedLimit ?? speedLimit,
    useAccounts: changes.useAccounts ?? useAccounts,
    autoReconnect: changes.autoReconnect ?? autoReconnect,
    clipboardMonitoring: changes.clipboardMonitoring ?? clipboardMonitoring,
    startAfterMove: changes.startAfterMove ?? startAfterMove,
    autoConfirm: changes.autoConfirm ?? autoConfirm,
  );
}

/// What is wrong with a premium account.
enum AccountProblem {
  /// The account has run out.
  expired,

  /// The file host refused the login.
  invalid,

  /// The account is resting for a while, as after its traffic ran out.
  waiting,

  /// The file host's plugin failed to check the account.
  failed,
}

/// An account at a file host that JDownloader downloads with.
@immutable
final class const PremiumAccount({
  /// The account's id in JDownloader.
  required final String id,

  /// The file host.
  required final String host,

  /// The login name.
  required final String username,

  /// Whether JDownloader uses the account.
  required final bool enabled,

  /// What is wrong with the account, or null when nothing is.
  final AccountProblem? problem,

  /// The file host's own words about the problem.
  final String? problemText,

  /// When the account runs out, or null for never.
  final DateTime? validUntil,

  /// The traffic left in bytes, or null without a limit.
  final int? trafficLeft,

  /// The traffic the account allows in bytes, or null without a limit.
  final int? trafficMax,
}) {
  /// Creates the account.
  this;
}

/// A JDownloader's settings and its premium accounts.
final class const JDownloaderSettings({
  /// The options that can be changed.
  required final JDownloaderOptions options,

  /// The premium accounts in JDownloader's order.
  final List<PremiumAccount> accounts = const [],

  /// How long JDownloader waits after the last link arrived before it moves
  /// links by itself, when [JDownloaderOptions.autoConfirm] is on.
  final Duration autoConfirmDelay = const Duration(seconds: 15),
}) extends ServerSettings {
  /// Creates the settings.
  this;

  /// Returns the settings with the options of [changes] that are not null.
  ///
  /// [changes] the options that change.
  JDownloaderSettings merge(JDownloaderOptions changes) => JDownloaderSettings(
    options: options.merge(changes),
    accounts: accounts,
    autoConfirmDelay: autoConfirmDelay,
  );
}
