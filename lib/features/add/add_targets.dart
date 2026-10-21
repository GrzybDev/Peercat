import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderFamily;
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/data/preferences.dart';
import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/features/add/add_input.dart';
import 'package:peercat/features/sessions/session.dart';

/// What a server needs to take a group.
///
/// [group] the group to add.
Capability neededFor(AddGroup group) => switch (group) {
  MagnetGroup() => .addMagnet,
  TorrentGroup() => .addTorrentFile,
  LinksGroup() => .addLinks,
  ContainerGroup() => .addContainers,
};

/// What a server can add: what it reported, or before it answers, what its
/// program can.
///
/// [profile] the server.
/// [info] what the server reported, once connected.
Set<Capability> addCapabilitiesOf(ServerProfile profile, ServerInfo? info) =>
    info?.capabilities ??
    switch (profile.connection.kind) {
      .transmission => const {.addMagnet, .addTorrentFile},
      .jdownloader => const {.addLinks, .addContainers},
    };

/// The servers that take what a group needs, in the user's order.
final ProviderFamily<List<ServerProfile>, Capability> addTargetsProvider =
    Provider.family((ref, needed) {
      final profiles = ref.watch(profilesProvider);
      return [
        for (final profile in profiles)
          if (addCapabilitiesOf(
            profile,
            ref.watch(sessionProvider(profile.id).select((s) => s.info)),
          ).contains(needed))
            profile,
      ];
    });

/// The server a group goes to unless the user picks another: the one chosen
/// for its kind, else the only one or the first that takes it.
///
/// [targets] the servers that take the group.
/// [settings] the settings with the chosen servers.
/// [group] the group.
ServerProfile? defaultTarget(
  List<ServerProfile> targets,
  AppSettings settings,
  AddGroup group,
) {
  final chosen = settings.defaultServers[group.kind];
  return targets.firstWhereOrNull((profile) => profile.id == chosen) ??
      targets.firstOrNull;
}

/// The folders offered for a server: those last used from Peercat, then
/// the ones its items use most, with how many items each holds.
///
/// [history] the folders last used, newest first.
/// [items] the server's items.
List<(String, int)> folderSuggestions(
  List<String> history,
  Iterable<DownloadItem> items,
) {
  final counts = <String, int>{};
  for (final item in items) {
    if (item.savePath case final path? when path.isNotEmpty) {
      counts[path] = (counts[path] ?? 0) + 1;
    }
  }
  final frequent = counts.keys
      .whereNot(history.contains)
      .sorted((a, b) => counts[b]!.compareTo(counts[a]!));
  return [
    for (final path in [...history, ...frequent]) (path, counts[path] ?? 0),
  ];
}

/// The trackers a group brings that a torrent does not have yet.
///
/// [group] a magnet link or torrent file.
/// [known] the announce addresses the torrent has.
List<String> newTrackers(AddGroup group, Iterable<String> known) {
  final offered = switch (group) {
    MagnetGroup(:final link) => link.queryParametersAll['tr'] ?? const [],
    TorrentGroup(:final torrent) => torrent.trackers.flattened,
    _ => const <String>[],
  };
  final have = known.toSet();
  return {
    for (final url in offered)
      if (!have.contains(url)) url,
  }.toList();
}

/// The choices of the review step for one group.
final class const AddChoices({
  /// The folder to download to, or null for the server's default.
  final String? destination,

  /// Whether the item starts at once.
  final bool start = true,

  /// The labels the item gets.
  final Set<String> labels = const {},

  /// The indexes of a torrent's files not to download.
  final Set<int> unwantedFiles = const {},

  /// The package name for links, or null to let the server choose.
  final String? packageName,

  /// The password for unpacking archives, if any.
  final String? archivePassword,

  /// The links of a links group to leave out.
  final Set<Uri> skippedLinks = const {},

  /// What the review kept of the server's check of a links group, if it
  /// made one.
  final CheckedLinks? checkedLinks,

  /// How strongly a torrent competes for bandwidth, or null for the
  /// server's own choice.
  final TorrentPriority? priority,

  /// The most peers of a torrent, or null for the server's default.
  final int? peerLimit,

  /// Whether a torrent goes to the top of its queue.
  final bool queueFirst = false,
}) {
  /// Creates the choices.
  this;

  /// The request that adds [group] with these choices.
  ///
  /// [group] the group.
  AddRequest requestFor(AddGroup group) => switch (group) {
    MagnetGroup(:final link) => AddMagnet(
      link,
      priority: priority,
      peerLimit: peerLimit,
      queueFirst: queueFirst,
      destination: destination,
      startPaused: !start,
      labels: labels,
    ),
    TorrentGroup(:final file) => AddTorrentFile(
      file.bytes,
      unwantedFiles: unwantedFiles,
      priority: priority,
      peerLimit: peerLimit,
      queueFirst: queueFirst,
      destination: destination,
      startPaused: !start,
      labels: labels,
    ),
    LinksGroup(:final links) => AddLinks(
      [
        for (final link in links)
          if (!skippedLinks.contains(link)) link,
      ],
      packageName: packageName,
      archivePassword: archivePassword,
      checked: checkedLinks,
      destination: destination,
      startPaused: !start,
      labels: labels,
    ),
    ContainerGroup(:final file, :final type) => AddContainer(
      file.bytes,
      type,
      destination: destination,
      startPaused: !start,
    ),
  };
}
