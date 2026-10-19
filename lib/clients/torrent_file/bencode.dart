part of 'torrent_metainfo.dart';

const _i = 0x69;
const _l = 0x6c;
const _d = 0x64;
const _e = 0x65;
const _colon = 0x3a;
const _zero = 0x30;
const _nine = 0x39;

// Real torrents nest a few levels deep; the limit keeps a hostile file from
// exhausting the stack.
const _maxDepth = 64;

final _integer = RegExp(r'^(0|-?[1-9][0-9]*)$');

/// A decoded dictionary that remembers where it lies in the input, so the
/// info hash can be taken over the original bytes.
final class _Dictionary extends MapView<String, Object> {
  new(super.map, this.start, this.end);

  final int start;
  final int end;
}

/// Reads bencoded values: integers as [int], byte strings as [Uint8List],
/// lists as [List] and dictionaries as [_Dictionary].
final class _Bencode {
  new(this._bytes);

  final Uint8List _bytes;
  int _offset = 0;

  Object read([int depth = 0]) {
    if (depth > _maxDepth) throw const InvalidTorrentFile('Nested too deeply');
    return switch (_peek()) {
      _i => _readInteger(),
      _l => _readList(depth),
      _d => _readDictionary(depth),
      >= _zero && <= _nine => _readBytes(),
      final byte => throw InvalidTorrentFile('Unexpected $byte at $_offset'),
    };
  }

  int _peek() {
    if (_offset >= _bytes.length) {
      throw const InvalidTorrentFile('Unexpected end of data');
    }
    return _bytes[_offset];
  }

  int _readInteger() {
    final end = _indexOf(_e, from: ++_offset);
    final text = ascii.decode(_bytes.sublist(_offset, end), allowInvalid: true);
    final value = _integer.hasMatch(text) ? int.tryParse(text) : null;
    if (value == null) throw InvalidTorrentFile('Bad integer "$text"');
    _offset = end + 1;
    return value;
  }

  Uint8List _readBytes() {
    final colon = _indexOf(_colon, from: _offset);
    final text = ascii.decode(
      _bytes.sublist(_offset, colon),
      allowInvalid: true,
    );
    final length = _integer.hasMatch(text) ? int.tryParse(text) : null;
    final start = colon + 1;
    if (length == null || length < 0 || length > _bytes.length - start) {
      throw InvalidTorrentFile('Bad string length "$text"');
    }
    _offset = start + length;
    return Uint8List.sublistView(_bytes, start, _offset);
  }

  List<Object> _readList(int depth) {
    _offset++;
    final list = <Object>[];
    while (_peek() != _e) {
      list.add(read(depth + 1));
    }
    _offset++;
    return list;
  }

  _Dictionary _readDictionary(int depth) {
    final start = _offset++;
    final map = <String, Object>{};
    while (_peek() != _e) {
      if (_peek() < _zero || _peek() > _nine) {
        throw InvalidTorrentFile('Dictionary key expected at $_offset');
      }
      final key = utf8.decode(_readBytes(), allowMalformed: true);
      map[key] = read(depth + 1);
    }
    return _Dictionary(map, start, ++_offset);
  }

  int _indexOf(int byte, {required int from}) {
    final index = _bytes.indexOf(byte, from);
    if (index < 0) throw const InvalidTorrentFile('Unexpected end of data');
    return index;
  }
}
