import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:peercat/clients/torrent_file/torrent_metainfo.dart';
import 'package:peercat/data/app_settings.dart';
import 'package:peercat/domain/intake_item.dart';

/// A file chosen or received for adding, with its contents.
@immutable
final class const PickedFile({
  /// The file's name.
  required final String name,

  /// The file's contents.
  required final Uint8List bytes,
}) {
  /// Creates the file.
  this;

  /// The container format, for a link container.
  ContainerType? get container =>
      ContainerType.values.asNameMap()[name.split('.').last.toLowerCase()];

  /// The torrent the file describes, or null when it is no torrent.
  TorrentMetainfo? get torrent {
    if (!name.toLowerCase().endsWith('.torrent')) return null;
    try {
      return TorrentMetainfo.parse(bytes);
    } on InvalidTorrentFile {
      return null;
    }
  }
}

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

/// A torrent from a `.torrent` file read on this device.
final class TorrentGroup extends AddGroup {
  /// Creates the group.
  ///
  /// [file] the file.
  /// [torrent] what the file describes.
  const new(this.file, this.torrent);

  /// The file.
  final PickedFile file;

  /// What the file describes.
  final TorrentMetainfo torrent;

  @override
  IntakeKind get kind => .torrent;
}

/// Links to files on file hosts, added as one package.
final class LinksGroup extends AddGroup {
  /// Creates the group.
  ///
  /// [links] the links.
  const new(this.links);

  /// The links.
  final List<Uri> links;

  /// The file hosts of the links.
  List<String> get hosts => {for (final link in links) link.host}.toList();

  @override
  IntakeKind get kind => .container;
}

/// A link container such as `.dlc`, `.nzb` or Metalink.
final class ContainerGroup extends AddGroup {
  /// Creates the group.
  ///
  /// [file] the file.
  /// [type] its format.
  const new(this.file, this.type);

  /// The file.
  final PickedFile file;

  /// Its format.
  final ContainerType type;

  @override
  IntakeKind get kind => switch (type) {
    .nzb => .nzb,
    .metalink || .meta4 => .metalink,
    _ => .container,
  };
}

final _hash = RegExp(r'^([0-9a-fA-F]{40}|[A-Z2-7]{32})$');

/// Splits pasted text into what can be added: each magnet link, bare info
/// hash and `.torrent` address on its own, and every other web link in one
/// package.
///
/// [text] the text, such as a list of links or a whole message.
List<AddGroup> parseText(String text) {
  final groups = <AddGroup>[];
  final links = <Uri>[];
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
        } else {
          links.add(uri);
        }
    }
  }
  return [...groups, if (links.isNotEmpty) LinksGroup(links)];
}

/// Turns chosen or received files into groups, skipping those Peercat
/// cannot add.
///
/// [files] the files.
List<AddGroup> parseFiles(Iterable<PickedFile> files) => [
  for (final file in files)
    if (file.torrent case final torrent?)
      TorrentGroup(file, torrent)
    else if (file.container case final type?)
      ContainerGroup(file, type)
    // A plain list of links, one per line, as JDownloader exports it.
    else if (file.name.toLowerCase().endsWith('.txt'))
      ...parseText(utf8.decode(file.bytes, allowMalformed: true)),
];
