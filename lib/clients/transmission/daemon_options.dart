import 'dart:math';

import 'package:peercat/domain/server_settings.dart';

/// The session fields that hold the daemon's settings.
///
/// [since400] whether the daemon is 4.0 or newer, which added the scripts
/// for added and seeded torrents and the default trackers.
List<String> daemonFields({required bool since400}) => [
  'download_dir',
  'incomplete_dir_enabled',
  'incomplete_dir',
  'rename_partial_files',
  'start_added_torrents',
  'trash_original_torrent_files',
  'cache_size_mib',
  'speed_limit_down_enabled',
  'speed_limit_down',
  'speed_limit_up_enabled',
  'speed_limit_up',
  'alt_speed_enabled',
  'alt_speed_down',
  'alt_speed_up',
  'alt_speed_time_enabled',
  'alt_speed_time_begin',
  'alt_speed_time_end',
  'alt_speed_time_day',
  'download_queue_enabled',
  'download_queue_size',
  'seed_queue_enabled',
  'seed_queue_size',
  'queue_stalled_enabled',
  'queue_stalled_minutes',
  'seed_ratio_limited',
  'seed_ratio_limit',
  'idle_seeding_limit_enabled',
  'idle_seeding_limit',
  'peer_port',
  'peer_port_random_on_start',
  'port_forwarding_enabled',
  'encryption',
  'pex_enabled',
  'dht_enabled',
  'lpd_enabled',
  'utp_enabled',
  'peer_limit_global',
  'peer_limit_per_torrent',
  'blocklist_enabled',
  'blocklist_url',
  'blocklist_size',
  'script_torrent_done_enabled',
  'script_torrent_done_filename',
  if (since400) ...[
    'script_torrent_added_enabled',
    'script_torrent_added_filename',
    'script_torrent_done_seeding_enabled',
    'script_torrent_done_seeding_filename',
    'default_trackers',
  ],
  'version',
  'rpc_version',
  'rpc_version_semver',
  'config_dir',
  'units',
];

/// Builds the daemon's settings from its session fields.
///
/// [session] the snake_case session fields.
/// [jsonRpc] whether the daemon speaks JSON-RPC 2.0.
/// [speedUnit] the bytes of the daemon's speed unit.
DaemonSettings daemonSettingsOf(
  Map<String, Object?> session, {
  required bool jsonRpc,
  required int speedUnit,
}) {
  bool? flag(String key) => switch (session[key]) {
    final bool value => value,
    final num value => value != 0,
    _ => null,
  };
  int? number(String key) => (session[key] as num?)?.toInt();
  String? text(String key) => session[key] as String?;
  int? speed(String key) => switch (number(key)) {
    final kilo? => kilo * speedUnit,
    null => null,
  };
  Duration? minutes(String key) => switch (number(key)) {
    final minutes? => Duration(minutes: minutes),
    null => null,
  };
  final days = number('alt_speed_time_day');
  return DaemonSettings(
    options: DaemonOptions(
      downloadDir: text('download_dir'),
      incompleteDirEnabled: flag('incomplete_dir_enabled'),
      incompleteDir: text('incomplete_dir'),
      renamePartialFiles: flag('rename_partial_files'),
      startAddedTorrents: flag('start_added_torrents'),
      trashOriginalTorrentFiles: flag('trash_original_torrent_files'),
      cacheSizeMegabytes: number('cache_size_mib'),
      downloadLimited: flag('speed_limit_down_enabled'),
      downloadLimit: speed('speed_limit_down'),
      uploadLimited: flag('speed_limit_up_enabled'),
      uploadLimit: speed('speed_limit_up'),
      slowMode: flag('alt_speed_enabled'),
      slowDownloadLimit: speed('alt_speed_down'),
      slowUploadLimit: speed('alt_speed_up'),
      slowSchedule: flag('alt_speed_time_enabled'),
      slowFrom: minutes('alt_speed_time_begin'),
      slowUntil: minutes('alt_speed_time_end'),
      slowDays: days == null
          ? null
          : {
              for (var day = DateTime.monday; day <= DateTime.sunday; day++)
                if (days & _dayBit(day) != 0) day,
            },
      downloadQueueEnabled: flag('download_queue_enabled'),
      downloadQueueSize: number('download_queue_size'),
      seedQueueEnabled: flag('seed_queue_enabled'),
      seedQueueSize: number('seed_queue_size'),
      stalledQueueEnabled: flag('queue_stalled_enabled'),
      stalledAfter: minutes('queue_stalled_minutes'),
      ratioLimited: flag('seed_ratio_limited'),
      ratioLimit: (session['seed_ratio_limit'] as num?)?.toDouble(),
      idleLimited: flag('idle_seeding_limit_enabled'),
      idleLimit: minutes('idle_seeding_limit'),
      peerPort: number('peer_port'),
      randomPortOnStart: flag('peer_port_random_on_start'),
      portForwarding: flag('port_forwarding_enabled'),
      encryption: switch (session['encryption']) {
        'required' => .required,
        'preferred' => .preferred,
        'allowed' || 'tolerated' => .allowed,
        _ => null,
      },
      peerExchange: flag('pex_enabled'),
      dht: flag('dht_enabled'),
      localPeerDiscovery: flag('lpd_enabled'),
      utp: flag('utp_enabled'),
      peerLimit: number('peer_limit_global'),
      peerLimitPerTorrent: number('peer_limit_per_torrent'),
      blocklistEnabled: flag('blocklist_enabled'),
      blocklistUrl: text('blocklist_url'),
      doneScriptEnabled: flag('script_torrent_done_enabled'),
      doneScript: text('script_torrent_done_filename'),
      addedScriptEnabled: flag('script_torrent_added_enabled'),
      addedScript: text('script_torrent_added_filename'),
      seedingDoneScriptEnabled: flag('script_torrent_done_seeding_enabled'),
      seedingDoneScript: text('script_torrent_done_seeding_filename'),
      defaultTrackers: text('default_trackers'),
    ),
    version: '${session['version'] ?? ''}',
    rpcVersion: '${session['rpc_version_semver'] ?? session['rpc_version']}',
    jsonRpc: jsonRpc,
    blocklistSize: max(0, number('blocklist_size') ?? 0),
    configDir: text('config_dir'),
  );
}

/// Returns a speed limit in the daemon's speed unit, at least 1, as the
/// daemon lets nothing through at a limit of 0.
///
/// [bytesPerSecond] the limit in bytes per second.
/// [speedUnit] the bytes of the daemon's speed unit.
int daemonSpeed(int bytesPerSecond, int speedUnit) =>
    max(1, (bytesPerSecond / speedUnit).round());

/// The session fields that carry changed options to the daemon.
///
/// [options] the options that change.
/// [jsonRpc] whether the daemon speaks JSON-RPC 2.0, which names the
/// encryption that takes both kinds of connection differently.
/// [speedUnit] the bytes of the daemon's speed unit.
Map<String, Object?> daemonValues(
  DaemonOptions options, {
  required bool jsonRpc,
  required int speedUnit,
}) {
  int kilo(int bytesPerSecond) => daemonSpeed(bytesPerSecond, speedUnit);
  return {
    'download_dir': ?options.downloadDir,
    'incomplete_dir_enabled': ?options.incompleteDirEnabled,
    'incomplete_dir': ?options.incompleteDir,
    'rename_partial_files': ?options.renamePartialFiles,
    'start_added_torrents': ?options.startAddedTorrents,
    'trash_original_torrent_files': ?options.trashOriginalTorrentFiles,
    'cache_size_mib': ?options.cacheSizeMegabytes,
    'speed_limit_down_enabled': ?options.downloadLimited,
    if (options.downloadLimit case final limit?)
      'speed_limit_down': kilo(limit),
    'speed_limit_up_enabled': ?options.uploadLimited,
    if (options.uploadLimit case final limit?) 'speed_limit_up': kilo(limit),
    'alt_speed_enabled': ?options.slowMode,
    if (options.slowDownloadLimit case final limit?)
      'alt_speed_down': kilo(limit),
    if (options.slowUploadLimit case final limit?) 'alt_speed_up': kilo(limit),
    'alt_speed_time_enabled': ?options.slowSchedule,
    if (options.slowFrom case final from?)
      'alt_speed_time_begin': from.inMinutes,
    if (options.slowUntil case final until?)
      'alt_speed_time_end': until.inMinutes,
    if (options.slowDays case final days?)
      'alt_speed_time_day': days.fold<int>(
        0,
        (mask, day) => mask | _dayBit(day),
      ),
    'download_queue_enabled': ?options.downloadQueueEnabled,
    'download_queue_size': ?options.downloadQueueSize,
    'seed_queue_enabled': ?options.seedQueueEnabled,
    'seed_queue_size': ?options.seedQueueSize,
    'queue_stalled_enabled': ?options.stalledQueueEnabled,
    if (options.stalledAfter case final after?)
      'queue_stalled_minutes': after.inMinutes,
    'seed_ratio_limited': ?options.ratioLimited,
    'seed_ratio_limit': ?options.ratioLimit,
    'idle_seeding_limit_enabled': ?options.idleLimited,
    if (options.idleLimit case final limit?)
      'idle_seeding_limit': limit.inMinutes,
    'peer_port': ?options.peerPort,
    'peer_port_random_on_start': ?options.randomPortOnStart,
    'port_forwarding_enabled': ?options.portForwarding,
    if (options.encryption case final encryption?)
      'encryption': switch (encryption) {
        .allowed => jsonRpc ? 'allowed' : 'tolerated',
        .preferred => 'preferred',
        .required => 'required',
      },
    'pex_enabled': ?options.peerExchange,
    'dht_enabled': ?options.dht,
    'lpd_enabled': ?options.localPeerDiscovery,
    'utp_enabled': ?options.utp,
    'peer_limit_global': ?options.peerLimit,
    'peer_limit_per_torrent': ?options.peerLimitPerTorrent,
    'blocklist_enabled': ?options.blocklistEnabled,
    'blocklist_url': ?options.blocklistUrl,
    'script_torrent_done_enabled': ?options.doneScriptEnabled,
    'script_torrent_done_filename': ?options.doneScript,
    'script_torrent_added_enabled': ?options.addedScriptEnabled,
    'script_torrent_added_filename': ?options.addedScript,
    'script_torrent_done_seeding_enabled': ?options.seedingDoneScriptEnabled,
    'script_torrent_done_seeding_filename': ?options.seedingDoneScript,
    'default_trackers': ?options.defaultTrackers,
  };
}

// The daemon's bit of a weekday: Sunday 1, Monday 2, up to Saturday 64.
int _dayBit(int weekday) => weekday == DateTime.sunday ? 1 : 1 << weekday;
