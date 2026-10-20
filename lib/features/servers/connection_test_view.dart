import 'package:peercat/domain/server.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The name of a kind of program.
///
/// [strings] the texts of the user's language.
/// [kind] the kind.
String programName(AppLocalizations strings, ClientKind kind) => switch (kind) {
  .transmission => strings.programTransmission,
  .jdownloader => strings.programJdownloader,
};

/// The program a connected server runs with its version, such as
/// "Transmission 4.1.0".
///
/// [strings] the texts of the user's language.
/// [info] what the server is.
String programVersion(AppLocalizations strings, ServerInfo info) =>
    '${programName(strings, info.kind)} ${info.version}';

/// A fingerprint in colon-separated pairs of capital hex digits, as servers
/// print theirs.
///
/// [hex] the fingerprint in hexadecimal.
String fingerprintPairs(String hex) => [
  for (var index = 0; index + 1 < hex.length; index += 2)
    hex.substring(index, index + 2).toUpperCase(),
].join(':');
