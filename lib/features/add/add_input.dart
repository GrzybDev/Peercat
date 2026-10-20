import 'package:meta/meta.dart';
import 'package:peercat/data/app_settings.dart';

/// One thing to add, reviewed and sent on its own.
@immutable
sealed class AddGroup {
  const new();

  /// The kind of intake the group is, for the default server.
  IntakeKind get kind;
}

/// A torrent from a magnet link or the address of a `.torrent` file.
final class MagnetGroup extends AddGroup {
  /// Creates the group.
  ///
  /// [link] the link.
  const new(this.link);

  /// The link.
  final Uri link;

  /// The name the link carries, if any.
  String? get name => link.queryParameters['dn'];

  @override
  IntakeKind get kind => .magnet;
}

final _hash = RegExp(r'^([0-9a-fA-F]{40}|[A-Z2-7]{32})$');

/// Picks what can be added out of pasted text: each magnet link, bare info
/// hash and `.torrent` address on its own.
///
/// [text] the text, such as a list of links or a whole message.
List<AddGroup> parseText(String text) {
  final groups = <AddGroup>[];
  for (final word in text.split(RegExp(r'[\s<>"]+'))) {
    final value = word.trim();
    if (value.isEmpty) continue;
    if (_hash.hasMatch(value)) {
      groups.add(MagnetGroup(Uri.parse('magnet:?xt=urn:btih:$value')));
      continue;
    }
    final uri = Uri.tryParse(value);
    if (uri == null) continue;
    switch (uri.scheme.toLowerCase()) {
      case 'magnet':
        groups.add(MagnetGroup(uri));
      case 'http' || 'https' || 'ftp' when uri.host.isNotEmpty:
        if (uri.path.toLowerCase().endsWith('.torrent')) {
          groups.add(MagnetGroup(uri));
        }
    }
  }
  return groups;
}
