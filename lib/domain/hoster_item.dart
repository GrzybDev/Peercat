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
@immutable
final class const HosterLink({
  /// The link's id.
  required final ItemId id,

  /// The file name.
  required final String name,

  /// What the link is doing.
  required final ItemState state,

  /// The server's structured description of the state, not translated.
  required final String rawState,

  /// The id the link takes in the download queue once its package is
  /// started, when the server gives it another one there.
  final ItemId? startedId,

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

  /// Returns this link with newer progress.
  ///
  /// [doneBytes] the bytes already downloaded.
  /// [downloadRate] the download speed.
  HosterLink withProgress({
    required int? doneBytes,
    required int downloadRate,
  }) => HosterLink(
    id: id,
    startedId: startedId,
    name: name,
    state: state,
    rawState: rawState,
    statusText: statusText,
    host: host,
    url: url,
    sizeBytes: sizeBytes,
    doneBytes: doneBytes,
    downloadRate: downloadRate,
    eta: eta,
    waitUntil: waitUntil,
    enabled: enabled,
    priority: priority,
    availability: availability,
    errorText: errorText,
    addedAt: addedAt,
    finishedAt: finishedAt,
  );

  @override
  bool operator ==(Object other) =>
      other is HosterLink &&
      other.id == id &&
      other.startedId == startedId &&
      other.name == name &&
      other.state == state &&
      other.rawState == rawState &&
      other.statusText == statusText &&
      other.host == host &&
      other.url == url &&
      other.sizeBytes == sizeBytes &&
      other.doneBytes == doneBytes &&
      other.downloadRate == downloadRate &&
      other.eta == eta &&
      other.waitUntil == waitUntil &&
      other.enabled == enabled &&
      other.priority == priority &&
      other.availability == availability &&
      other.errorText == errorText &&
      other.addedAt == addedAt &&
      other.finishedAt == finishedAt;

  @override
  int get hashCode => Object.hash(id, state, doneBytes, downloadRate);
}

/// Facts that only packages of links from file hosts have.
@immutable
final class const PackageExtras({
  /// The file hosts the links come from.
  final List<String> hosts = const [],

  /// The links with their states.
  final List<HosterLink> links = const [],

  /// How urgently the package downloads.
  final HosterPriority priority = .normal,

  /// The package's comment.
  final String? comment,

  /// Whether the server is still finding out whether the file hosts have
  /// the files of links whose availability is unknown.
  final bool checking = false,
}) extends ItemExtras {
  /// Creates the facts.
  this;

  @override
  bool operator ==(Object other) =>
      other is PackageExtras &&
      const ListEquality<String>().equals(other.hosts, hosts) &&
      const ListEquality<HosterLink>().equals(other.links, links) &&
      other.priority == priority &&
      other.comment == comment &&
      other.checking == checking;

  @override
  int get hashCode => Object.hash(Object.hashAll(links), priority);
}

/// Where unpacking an archive stands.
enum ExtractionState {
  /// Not unpacked, for example while parts are missing.
  pending,

  /// Waiting for its turn.
  queued,

  /// Being unpacked.
  running,

  /// Unpacked.
  succeeded,

  /// Not unpacked because the password is wrong or missing.
  wrongPassword,

  /// Not unpacked because of another error.
  failed,
}

/// Whether one part of an archive is on disk.
enum ArchivePartState {
  /// Downloaded completely.
  complete,

  /// Partly downloaded.
  incomplete,

  /// Not downloaded.
  missing,
}

/// An archive in a package of links.
final class const PackageArchive({
  /// The server's id of the archive.
  required final String id,

  /// The archive's name.
  required final String name,

  /// Where unpacking stands.
  required final ExtractionState state,

  /// The parts by file name.
  final Map<String, ArchivePartState> parts = const {},

  /// The password used for unpacking, if one is set.
  final String? password,
}) {
  /// Creates the archive.
  this;
}

/// Everything about one package of links shown in its details.
final class const PackageDetails({
  /// The package, with its links' addresses.
  required final DownloadItem item,

  /// The archives in the package.
  final List<PackageArchive> archives = const [],
}) extends ItemDetails {
  /// Creates the details.
  this;
}

/// One package in the link grabber, where links wait for review before they
/// download.
final class const LinkGrabberPackage({
  /// The package's id.
  required final ItemId id,

  /// The package's name.
  required final String name,

  /// The links, each with whether its file is still there.
  required final List<HosterLink> links,

  /// The total size in bytes, or null when unknown.
  final int? sizeBytes,

  /// The folder the package will download to.
  final String? savePath,

  /// The file hosts the links come from.
  final List<String> hosts = const [],
}) {
  /// Creates the package.
  this;
}

/// The link grabber of a server at one moment.
final class const LinkGrabberSnapshot({
  /// The packages, in their order.
  required final List<LinkGrabberPackage> packages,

  /// Whether the server is still collecting or checking links.
  required final bool collecting,
}) {
  /// Creates the snapshot.
  this;
}

/// What a captcha asks for.
enum CaptchaKind {
  /// The text in an image.
  text,

  /// One point in an image.
  click,

  /// Several points in an image.
  multiClick,

  /// A challenge solved in a browser, such as reCAPTCHA or hCaptcha.
  browser,

  /// A kind Peercat does not know.
  other,
}

/// A captcha that a download waits for a person to solve.
final class const CaptchaRequest({
  /// The captcha's id.
  required final ItemId id,

  /// What the captcha asks for.
  required final CaptchaKind kind,

  /// The file host that asks.
  required final String host,

  /// When the server stops waiting, by this device's clock.
  required final DateTime expiresAt,

  /// The server's name for the captcha's type.
  required final String rawType,

  /// The package that waits, when known.
  final ItemId? item,

  /// The file host's instructions, if any.
  final String? explanation,
}) extends AttentionItem {
  /// Creates the request.
  this;
}

/// One of the values a person can pick for a field of a dialog's answer.
final class const DialogOption({
  /// The value sent back to the server.
  required final String value,

  /// The server's description of the value, in the server's language.
  required final String label,
}) {
  /// Creates the option.
  this;
}

/// A field of a dialog's answer, besides the choice to accept or decline.
final class const DialogField({
  /// The server's name of the field.
  required final String name,

  /// The server's name of the field's type.
  required final String type,

  /// The values to pick from, empty for a field to fill in.
  final List<DialogOption> options = const [],
}) {
  /// Creates the field.
  this;
}

/// A question of the server's own that blocks its work until someone answers.
final class const ServerDialog({
  /// The dialog's id.
  required final ItemId id,

  /// The server's name for the dialog's type.
  required final String type,

  /// The title, if any.
  final String? title,

  /// The question, if any.
  final String? message,

  /// When the server answers by itself, by this device's clock.
  final DateTime? expiresAt,

  /// The fields the answer may fill in.
  final List<DialogField> fields = const [],

  /// Whether the server can keep the answer for next time.
  final bool canRemember = false,

  /// Every property the server sent, for dialogs Peercat does not know.
  final Map<String, Object?> properties = const {},
}) extends AttentionItem {
  /// Creates the dialog.
  this;
}
