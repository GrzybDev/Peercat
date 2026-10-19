part of 'item.dart';

/// How urgently a link downloads compared with the others.
enum HosterPriority {
  /// Last of all.
  lowest,

  /// Much later than usual.
  lower,

  /// Later than usual.
  low,

  /// In the usual order.
  normal,

  /// Sooner than usual.
  high,

  /// Much sooner than usual.
  higher,

  /// First of all.
  highest,
}

/// Whether a file host still offers a link's file.
enum LinkAvailability {
  /// The file is there.
  online,

  /// The file is gone.
  offline,

  /// Not checked yet, or the host would not say.
  unknown,
}

/// One link of a package: a file from one file host.
final class const HosterLink({
  /// The link's id.
  required final ItemId id,

  /// The file name.
  required final String name,

  /// What the link is doing.
  required final ItemState state,

  /// The server's structured description of the state, not translated.
  required final String rawState,

  /// The server's own status text, in the server's language.
  final String statusText = '',

  /// The file host.
  final String? host,

  /// The link's address, known in details.
  final String? url,

  /// The file size in bytes, or null when unknown.
  final int? sizeBytes,

  /// The bytes already downloaded, or null when unknown.
  final int? doneBytes,

  /// The download speed in bytes per second.
  final int downloadRate = 0,

  /// The time left, or null when unknown or not downloading.
  final Duration? eta,

  /// When a wait for the file host ends, by this device's clock.
  final DateTime? waitUntil,

  /// Whether the link may download.
  final bool enabled = true,

  /// How urgently the link downloads.
  final HosterPriority priority = .normal,

  /// Whether the file host still offers the file.
  final LinkAvailability availability = .unknown,

  /// What went wrong: a download error, or a failed unpacking of a finished
  /// file.
  final String? errorText,

  /// When the link was added.
  final DateTime? addedAt,

  /// When the link finished downloading.
  final DateTime? finishedAt,
}) {
  /// Creates a link.
  this;
}

/// Facts that only packages of links from file hosts have.
final class const PackageExtras({
  /// The file hosts the links come from.
  final List<String> hosts = const [],

  /// The links with their states.
  final List<HosterLink> links = const [],

  /// How urgently the package downloads.
  final HosterPriority priority = .normal,

  /// The package's comment.
  final String? comment,
}) extends ItemExtras {
  /// Creates the facts.
  this;
}

/// Everything about one package of links shown in its details.
final class const PackageDetails({
  /// The package, with its links' addresses.
  required final DownloadItem item,
}) extends ItemDetails {
  /// Creates the details.
  this;
}
