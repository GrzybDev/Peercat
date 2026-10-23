import 'dart:typed_data';

import 'package:peercat/domain/add_request.dart';
import 'package:peercat/domain/capability.dart';
import 'package:peercat/domain/command.dart';
import 'package:peercat/domain/item.dart';
import 'package:peercat/domain/server.dart';
import 'package:peercat/domain/server_settings.dart';

/// One connected download program, behind the same interface for every kind.
///
/// Every method throws a [ClientFailure] when the server cannot be reached or
/// refuses the request.
abstract interface class DownloadClient {
  /// Connects, detects the server's version and what it supports.
  Future<ServerInfo> connect();

  /// Fetches every item and the server-wide numbers.
  ///
  /// Clients that can ask only for changes do so and keep the rest.
  ///
  /// [scope] what the poll is for; a hidden poll may leave out what only
  /// the screens show.
  Future<Snapshot> poll({PollScope scope = .front});

  /// Fetches an item's details.
  ///
  /// [id] the item.
  /// [scope] the part that is shown; clients that can fetch parts refresh
  /// only it and keep the rest from earlier fetches.
  Future<ItemDetails> details(ItemId id, {DetailsScope scope = .all});

  /// Carries out a command.
  ///
  /// [command] what to do; a command the server does not support throws
  /// [Unsupported].
  Future<void> execute(ClientCommand command);

  /// Adds a link or a file.
  ///
  /// [request] what to add, with the choices made in the review step.
  Future<AddResult> add(AddRequest request);

  /// Ends the connection and releases its resources.
  Future<void> close();
}

/// How one route to a server fares as a client connects.
enum RouteState {
  /// The client tries the route now.
  trying,

  /// The route did not answer.
  failed,

  /// The route answered and carries the connection.
  answered,
}

/// Hears which route a client tries as it connects and how it fares.
///
/// [route] the route, the address as written in the server's profile.
/// [state] how it fares.
typedef RouteListener = void Function(String route, RouteState state);

/// What a poll is for.
enum PollScope {
  /// Everything the screens show.
  front,

  /// What the tray and notifications need while Peercat is hidden.
  hidden,
}

/// The part of an item's details that is shown.
enum DetailsScope {
  /// Everything.
  all,

  /// The overview and the options.
  overview,

  /// The files.
  files,

  /// The trackers.
  trackers,

  /// The peers.
  peers,
}

/// A client whose server asks people to solve captchas.
abstract interface class CaptchaSource {
  /// Fetches the image of a captcha to solve.
  ///
  /// [id] the captcha.
  Future<Uint8List> captchaImage(ItemId id);

  /// Asks the server to wait longer for a captcha that someone is solving.
  ///
  /// [id] the captcha.
  Future<void> keepCaptchaAlive(ItemId id);
}

/// A client whose server checks links before they are added: whether their
/// file hosts still have the files, and how they make packages.
abstract interface class LinkCheckSource {
  /// Starts checking links, which wait apart from the downloads meanwhile.
  ///
  /// [links] the links.
  /// Returns the check's id, for [checked], [dropCheck] and [CheckedLinks].
  Future<String> checkLinks(List<Uri> links);

  /// Reads what a check found so far; it still runs while it is collecting.
  ///
  /// [check] the check's id.
  Future<LinkGrabberSnapshot> checked(String check);

  /// Removes the links of a check that will not be added.
  ///
  /// [check] the check's id.
  Future<void> dropCheck(String check);
}

/// A client whose server tells when something changed, so the app can poll
/// at once instead of waiting for the next tick.
abstract interface class ChangeSource {
  /// Tells about each change; refused credentials end the stream with
  /// [Unauthorized].
  Stream<void> changes();
}

/// A client whose server's own settings can be read; they change through
/// [DownloadClient.execute].
abstract interface class SettingsSource {
  /// Fetches the server's own settings.
  Future<ServerSettings> settings();
}

/// A client whose server can tell whether peers reach its port.
abstract interface class PortTestSource {
  /// Asks the server whether peers on the internet reach its port.
  ///
  /// [ipv6] whether to test over IPv6 rather than IPv4.
  Future<PortCheck> testPort({required bool ipv6});
}

/// A client whose server tells the free space of any of its folders.
abstract interface class FreeSpaceSource {
  /// Fetches the free space of a folder on the server.
  ///
  /// [path] the folder, as the server sees it.
  ///
  /// Returns the free bytes, or null when the server cannot tell, as for a
  /// folder that does not exist.
  Future<int?> freeSpaceAt(String path);
}

/// A client whose torrents have magnet links.
abstract interface class MagnetLinkSource {
  /// Fetches the magnet links of torrents in one request.
  ///
  /// [ids] the torrents.
  ///
  /// Returns the link of each torrent the server still has.
  Future<Map<ItemId, String>> magnetLinks(List<ItemId> ids);
}

/// A client whose server keeps accounts at file hosts.
abstract interface class AccountHostsSource {
  /// Fetches the file hosts the server takes accounts for.
  Future<List<String>> accountHosts();
}

/// Why a request to a server failed.
sealed class ClientFailure implements Exception {
  /// Creates the failure.
  const new();
}

/// The server refused the credentials.
final class Unauthorized extends ClientFailure {
  /// Creates the failure.
  const new();
}

/// The server could not be reached.
final class Unreachable extends ClientFailure {
  /// Creates the failure.
  ///
  /// [cause] the underlying error, for logs.
  /// [notConnected] whether no connection to the server could be opened, so
  /// that the failed request never reached it.
  const new(this.cause, {this.notConnected = false});

  /// The underlying error, for logs.
  final Object cause;

  /// Whether no connection to the server could be opened, so that the failed
  /// request never reached it.
  final bool notConnected;
}

/// The server did not answer in time.
final class TimedOut extends ClientFailure {
  /// Creates the failure.
  const new();
}

/// The server's certificate is not trusted; the user may trust it on this
/// first connection.
final class UntrustedCertificate extends ClientFailure {
  /// Creates the failure.
  ///
  /// [sha256] the certificate's SHA-256 fingerprint in hexadecimal.
  /// [subject] the certificate's subject.
  const new({required this.sha256, required this.subject});

  /// The certificate's SHA-256 fingerprint in hexadecimal.
  final String sha256;

  /// The certificate's subject.
  final String subject;
}

/// The server's answer does not follow its protocol.
final class ProtocolError extends ClientFailure {
  /// Creates the failure.
  ///
  /// [message] what was wrong, for logs.
  const new(this.message);

  /// What was wrong, for logs.
  final String message;
}

/// The server cannot do what was asked.
final class Unsupported extends ClientFailure {
  /// Creates the failure.
  ///
  /// [capability] what is missing.
  const new(this.capability);

  /// What is missing.
  final Capability capability;
}

/// The server understood the request and reported an error.
final class ServerError extends ClientFailure {
  /// Creates the failure.
  ///
  /// [message] the server's message.
  const new(this.message);

  /// The server's message.
  final String message;
}

/// The packages to start have no link that may download; nothing was sent.
final class NothingToStart extends ClientFailure {
  /// Creates the failure.
  ///
  /// [gone] whether the packages no longer wait for a start, as when the
  /// server started them by itself or they were removed there, rather than
  /// waiting with only links whose files are gone.
  const new({this.gone = false});

  /// Whether the packages no longer wait for a start, rather than waiting
  /// with only links whose files are gone.
  final bool gone;
}

/// The server asks to slow down.
final class RateLimited extends ClientFailure {
  /// Creates the failure.
  ///
  /// [retryAfter] how long to wait, when the server says.
  const new({this.retryAfter});

  /// How long to wait, when the server says.
  final Duration? retryAfter;
}
