import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/torrent_file/torrent_metainfo.dart';

// Invented torrents, bencoded by hand in parts; the expected info hashes were
// computed with Python's hashlib over the raw bytes of each info dictionary.
final _singleFile = [
  'd8:announce31:http://tracker.example/announce',
  '7:comment17:Made up for tests10:created by13:peercat-tests',
  '13:creation datei1760918400e',
  '4:infod6:lengthi1048576e4:name19:Invented.Single.iso',
  '12:piece lengthi262144e6:pieces80:${'A' * 80}e',
  'e',
];

final _multiFilePrivate = [
  'd8:announce25:http://a.example/announce',
  '13:announce-listll25:http://a.example/announce',
  '26:http://a2.example/announceel29:udp://b.example:1337/announceee',
  '4:infod5:filesld6:lengthi3000e4:pathl3:CD113:01 Intro.flaceed',
  '6:lengthi5000e4:pathl9:cover.jpgeee4:name14:Invented Album',
  '12:piece lengthi16384e6:pieces20:${'B' * 20}7:privatei1ee',
  'e',
];

final _unsortedInfoKeys = [
  'd4:infod4:name30:Zażółć gęślą jaźń.txt6:lengthi12e',
  '6:pieces20:${'C' * 20}12:piece lengthi16384ee',
  'e',
];

TorrentMetainfo _parse(List<String> parts) =>
    TorrentMetainfo.parse(Uint8List.fromList(utf8.encode(parts.join())));

void main() {
  group('TorrentMetainfo.parse', () {
    test('reads a single-file torrent with its creator details', () {
      final torrent = _parse(_singleFile);

      expect(torrent.name, 'Invented.Single.iso');
      expect(torrent.infoHash, 'c7d402c175102580bf57893e677e7c972be962a8');
      expect(torrent.files, hasLength(1));
      expect(torrent.files.single.index, 0);
      expect(torrent.files.single.path, 'Invented.Single.iso');
      expect(torrent.totalBytes, 1048576);
      expect(torrent.trackers, [
        ['http://tracker.example/announce'],
      ]);
      expect(torrent.isPrivate, isFalse);
      expect(torrent.comment, 'Made up for tests');
      expect(torrent.createdBy, 'peercat-tests');
      expect(torrent.createdAt, DateTime.utc(2025, 10, 20));
    });

    test('reads the files of a private multi-file torrent in order', () {
      final torrent = _parse(_multiFilePrivate);

      expect(torrent.infoHash, 'a4a2b803ae1164c32f418a81e32b183a3e5c4719');
      expect(torrent.isPrivate, isTrue);
      expect(
        [for (final file in torrent.files) (file.index, file.path)],
        [
          (0, 'Invented Album/CD1/01 Intro.flac'),
          (1, 'Invented Album/cover.jpg'),
        ],
      );
      expect(torrent.totalBytes, 8000);
      expect(torrent.comment, isNull);
      expect(torrent.createdAt, isNull);
    });

    test('takes the tiers of the announce list over the single announce', () {
      final torrent = _parse(_multiFilePrivate);

      expect(torrent.trackers, [
        ['http://a.example/announce', 'http://a2.example/announce'],
        ['udp://b.example:1337/announce'],
      ]);
    });

    test('hashes the original info bytes even when keys are unsorted', () {
      final torrent = _parse(_unsortedInfoKeys);

      expect(torrent.infoHash, '0c00ec36f82e008700f05ca30bd5f99a5454a53c');
      expect(torrent.name, 'Zażółć gęślą jaźń.txt');
      expect(torrent.trackers, isEmpty);
    });

    test('prefers the UTF-8 variants of names and paths', () {
      final torrent = _parse([
        'd4:infod5:filesld6:lengthi1e4:pathl5:a.txte10:path.utf-8l',
        '6:ą.txteee4:name1:x10:name.utf-87:Żółw',
        '12:piece lengthi16384e6:pieces20:${'D' * 20}ee',
      ]);

      expect(torrent.name, 'Żółw');
      expect(torrent.files.single.path, 'Żółw/ą.txt');
    });

    test('rejects what is not a version 1 torrent', () {
      for (final parts in [
        ['<!DOCTYPE html><html><body>Not found</body></html>'],
        ['li1ei2ee'],
        ['d8:announce5:x.come'],
        [
          'd4:infod4:name1:x12:piece lengthi16384e',
          '9:file treed1:xd0:d6:lengthi1eeeeee',
        ],
        _singleFile.take(3).toList(),
        ['d4:infod6:lengthi-0e4:name1:xee'],
        ['d4:infod6:lengthi01e4:name1:xee'],
        ['d4:infod6:length999:xe'],
        ['l' * 100, 'e' * 100],
      ]) {
        expect(
          () => _parse(parts),
          throwsA(isA<InvalidTorrentFile>()),
          reason: parts.join(),
        );
      }
    });
  });
}
