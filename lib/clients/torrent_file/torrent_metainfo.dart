import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

part 'bencode.dart';

/// A `.torrent` file that cannot be read.
final class InvalidTorrentFile implements Exception {
  /// Creates the exception.
  ///
  /// [message] what is wrong, for logs.
  const new(this.message);

  /// What is wrong, for logs.
  final String message;

  @override
  String toString() => 'InvalidTorrentFile: $message';
}

/// One file of a torrent, as its `.torrent` file describes it.
final class const MetainfoFile({
  /// The file's position in the torrent, which the server uses to select it.
  required final int index,

  /// The path inside the download folder, with `/` between the parts; for a
  /// torrent of several files it starts with the torrent's name.
  required final String path,

  /// The size in bytes.
  required final int sizeBytes,
}) {
  /// Creates the file.
  this;
}

/// What a `.torrent` file says about its torrent, for the review before
/// adding it.
final class const TorrentMetainfo({
  /// The torrent's name, also the folder of a torrent with several files.
  required final String name,

  /// The info hash (version 1) in lowercase hexadecimal.
  required final String infoHash,

  /// The files in torrent order.
  required final List<MetainfoFile> files,

  /// The announce URLs grouped in tiers, the first tier tried first.
  required final List<List<String>> trackers,

  /// Whether the torrent is private, which keeps it off DHT and peer
  /// exchange.
  final bool isPrivate = false,

  /// The comment of the torrent's creator.
  final String? comment,

  /// The program that created the torrent.
  final String? createdBy,

  /// When the torrent was created.
  final DateTime? createdAt,
}) {
  /// Creates the description.
  this;

  /// Reads a `.torrent` file.
  ///
  /// [bytes] the file's contents; throws [InvalidTorrentFile] when they are
  /// not a torrent of BitTorrent version 1 or a hybrid one.
  factory parse(Uint8List bytes) {
    final root = _Bencode(bytes).read();
    if (root is! _Dictionary) {
      throw const InvalidTorrentFile('Not a dictionary');
    }
    final info = root['info'];
    if (info is! _Dictionary) throw const InvalidTorrentFile('No info');
    final name = _text(info, 'name');
    if (name == null || name.isEmpty) {
      throw const InvalidTorrentFile('No name');
    }
    final created = root['creation date'];
    return TorrentMetainfo(
      name: name,
      infoHash: sha1.convert(bytes.sublist(info.start, info.end)).toString(),
      files: _files(info, name),
      trackers: _trackers(root),
      isPrivate: info['private'] == 1,
      comment: _text(root, 'comment'),
      createdBy: _text(root, 'created by'),
      createdAt: created is int && created > 0
          ? DateTime.fromMillisecondsSinceEpoch(created * 1000, isUtc: true)
          : null,
    );
  }

  /// The size of all files in bytes.
  int get totalBytes => files.fold(0, (sum, file) => sum + file.sizeBytes);

  static List<MetainfoFile> _files(_Dictionary info, String name) {
    final length = info['length'];
    if (length is int) {
      return [MetainfoFile(index: 0, path: name, sizeBytes: length)];
    }
    final entries = info['files'];
    if (entries is! List<Object> || entries.isEmpty) {
      throw const InvalidTorrentFile('No version 1 file list');
    }
    return [
      for (final (index, entry) in entries.indexed)
        _file(entry, index: index, name: name),
    ];
  }

  static MetainfoFile _file(
    Object entry, {
    required int index,
    required String name,
  }) {
    final size = entry is _Dictionary ? entry['length'] : null;
    final parts = entry is _Dictionary
        ? entry['path.utf-8'] ?? entry['path']
        : null;
    if (size is! int || parts is! List<Object> || parts.isEmpty) {
      throw InvalidTorrentFile('Bad file $index');
    }
    return MetainfoFile(
      index: index,
      path: [name, for (final part in parts) _decode(part)].join('/'),
      sizeBytes: size,
    );
  }

  static List<List<String>> _trackers(_Dictionary root) {
    final tiers = root['announce-list'];
    final announce = _text(root, 'announce');
    final result = [
      if (tiers is List<Object>)
        for (final tier in tiers)
          if (tier is List<Object>)
            [
              for (final url in tier)
                if (url is Uint8List && url.isNotEmpty) _decode(url),
            ],
    ]..removeWhere((tier) => tier.isEmpty);
    // An announce list replaces the single announce URL (BEP 12).
    if (result.isEmpty && announce != null && announce.isNotEmpty) {
      return [
        [announce],
      ];
    }
    return result;
  }

  static String? _text(Map<String, Object> dictionary, String key) {
    final value = dictionary['$key.utf-8'] ?? dictionary[key];
    return value is Uint8List ? _decode(value) : null;
  }

  static String _decode(Object value) {
    if (value is! Uint8List) throw const InvalidTorrentFile('Text expected');
    return utf8.decode(value, allowMalformed: true);
  }
}
