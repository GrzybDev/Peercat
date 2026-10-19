import 'dart:convert';
import 'dart:typed_data';

import 'package:peercat/clients/jdownloader/my_jdownloader_crypto.dart';

/// What Peercat keeps to use a My.JDownloader account: secrets derived from
/// the password and the current session, never the password itself.
///
/// Without the login secret ("tokens only") a session that cannot be renewed
/// needs the password again.
final class const MyJDownloaderSecrets({
  /// The account's e-mail address.
  required final String email,

  /// The secret that signs a new sign-in, or null to keep only the session.
  required final Uint8List? loginSecret,

  /// The secret the device keys of every session derive from.
  required final Uint8List deviceSecret,

  /// The current session's token.
  required final String sessionToken,

  /// The token that renews the session when it expires.
  required final String regainToken,

  /// The key that signs and encrypts the session's calls to the server.
  required final Uint8List serverToken,
}) {
  /// Creates the secrets.
  this;

  /// Reads secrets written by [toJson].
  ///
  /// [json] the stored values.
  factory fromJson(Map<String, Object?> json) {
    final login = json['loginSecret'] as String?;
    return MyJDownloaderSecrets(
      email: json['email']! as String,
      loginSecret: login == null ? null : base64.decode(login),
      deviceSecret: base64.decode(json['deviceSecret']! as String),
      sessionToken: json['sessionToken']! as String,
      regainToken: json['regainToken']! as String,
      serverToken: base64.decode(json['serverToken']! as String),
    );
  }

  /// The key that encrypts the session's calls to devices.
  Uint8List get deviceToken => sessionKeyOf(deviceSecret, sessionToken);

  /// Returns the values to keep in secure storage.
  Map<String, String> toJson() => {
    'email': email,
    if (loginSecret case final login?) 'loginSecret': base64.encode(login),
    'deviceSecret': base64.encode(deviceSecret),
    'sessionToken': sessionToken,
    'regainToken': regainToken,
    'serverToken': base64.encode(serverToken),
  };
}
