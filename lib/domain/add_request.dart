import 'dart:typed_data';

import 'package:peercat/domain/intake_item.dart';
import 'package:peercat/domain/item.dart';

/// Something to add to a server, with the choices made in the review step.
sealed class AddRequest {
  /// Creates the request.
  ///
  /// [destination] the folder to download to, or null for the server's
  /// default.
  /// [startPaused] whether the item waits instead of starting.
  /// [labels] the labels the item gets.
  const new({
    this.destination,
    this.startPaused = false,
    this.labels = const {},
  });

  /// The folder to download to, or null for the server's default.
  final String? destination;

  /// Whether the item waits instead of starting.
  final bool startPaused;

  /// The labels the item gets.
  final Set<String> labels;
}

/// Adds a torrent, with the choices only a torrent has.
sealed class AddTorrent extends AddRequest {
  /// Creates the request.
  ///
  /// [priority] how strongly the torrent competes for bandwidth, or null
  /// for the server's own choice.
  /// [peerLimit] the most peers connected, or null for the server's default.
  /// [queueFirst] whether the torrent goes to the top of its queue.
  /// [destination] the folder to download to.
  /// [startPaused] whether the torrent waits instead of starting.
  /// [labels] the labels the torrent gets.
  const new({
    this.priority,
    this.peerLimit,
    this.queueFirst = false,
    super.destination,
    super.startPaused,
    super.labels,
  });

  /// How strongly the torrent competes for bandwidth, or null for the
  /// server's own choice.
  final TorrentPriority? priority;

  /// The most peers connected, or null for the server's default.
  final int? peerLimit;

  /// Whether the torrent goes to the top of its queue.
  final bool queueFirst;
}

/// Adds a magnet link.
final class AddMagnet extends AddTorrent {
  /// Creates the request.
  ///
  /// [magnet] the link.
  /// [priority] how strongly the torrent competes for bandwidth.
  /// [peerLimit] the most peers connected.
  /// [queueFirst] whether the torrent goes to the top of its queue.
  /// [destination] the folder to download to.
  /// [startPaused] whether the torrent waits instead of starting.
  /// [labels] the labels the torrent gets.
  const new(
    this.magnet, {
    super.priority,
    super.peerLimit,
    super.queueFirst,
    super.destination,
    super.startPaused,
    super.labels,
  });

  /// The link.
  final Uri magnet;
}

/// Adds a torrent from the contents of a `.torrent` file read on this device,
/// so the server does not need access to the file.
final class AddTorrentFile extends AddTorrent {
  /// Creates the request.
  ///
  /// [metainfo] the bytes of the `.torrent` file.
  /// [unwantedFiles] the indexes of files not to download.
  /// [priority] how strongly the torrent competes for bandwidth.
  /// [peerLimit] the most peers connected.
  /// [queueFirst] whether the torrent goes to the top of its queue.
  /// [destination] the folder to download to.
  /// [startPaused] whether the torrent waits instead of starting.
  /// [labels] the labels the torrent gets.
  const new(
    this.metainfo, {
    this.unwantedFiles = const {},
    super.priority,
    super.peerLimit,
    super.queueFirst,
    super.destination,
    super.startPaused,
    super.labels,
  });

  /// The bytes of the `.torrent` file.
  final Uint8List metainfo;

  /// The indexes of files not to download.
  final Set<int> unwantedFiles;
}

/// Adds links to files on websites and file hosts.
final class AddLinks extends AddRequest {
  /// Creates the request.
  ///
  /// [links] the links.
  /// [packageName] the package name, or null to let the client choose.
  /// [archivePassword] the password for unpacking, if any.
  /// [checked] what the review kept of the server's check of the links,
  /// whose links are then added instead of [links].
  /// [destination] the folder to download to.
  /// [startPaused] whether the links wait in review instead of starting.
  /// [labels] the labels the package gets.
  const new(
    this.links, {
    this.packageName,
    this.archivePassword,
    this.checked,
    super.destination,
    super.startPaused,
    super.labels,
  });

  /// The links.
  final List<Uri> links;

  /// The package name, or null to let the client choose.
  final String? packageName;

  /// The password for unpacking, if any.
  final String? archivePassword;

  /// What the review kept of the server's check of the links, if it made
  /// one.
  final CheckedLinks? checked;
}

/// What the review kept of the links a server checked before adding them.
final class CheckedLinks {
  /// Creates the choice.
  ///
  /// [check] the check's id, as the server gave it.
  /// [skipped] the checked links left out.
  /// [packageNames] new names for the packages the check made.
  const new(
    this.check, {
    this.skipped = const {},
    this.packageNames = const {},
  });

  /// The check's id, as the server gave it.
  final String check;

  /// The checked links left out.
  final Set<ItemId> skipped;

  /// New names for the packages the check made.
  final Map<ItemId, String> packageNames;
}

/// Adds the links of a container file such as `.dlc`.
final class AddContainer extends AddRequest {
  /// Creates the request.
  ///
  /// [content] the bytes of the container file.
  /// [type] the container's format.
  /// [destination] the folder to download to.
  /// [startPaused] whether the links wait in review instead of starting.
  /// [labels] the labels the package gets.
  const new(
    this.content,
    this.type, {
    super.destination,
    super.startPaused,
    super.labels,
  });

  /// The bytes of the container file.
  final Uint8List content;

  /// The container's format.
  final ContainerType type;
}

/// What a server did with an add request.
final class const AddResult({
  /// The added item, or null when the server reports it later, as JDownloader
  /// does while it collects links.
  final ItemId? id,

  /// Whether the server already had the item.
  final bool duplicate = false,
}) {
  /// Creates the result.
  this;
}
