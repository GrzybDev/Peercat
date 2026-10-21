import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:math';
import 'dart:typed_data';

import 'package:peercat/clients/jdownloader/my_jdownloader_secrets.dart';
import 'package:peercat/data/profile_codec.dart';
import 'package:peercat/domain/local_paths.dart';
import 'package:peercat/domain/server.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/gcm.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/macs/hmac.dart';

/// A server with what it needs to connect, as one device hands it to another.
final class TransferredServer {
  /// Creates the server.
  ///
  /// [profile] the server profile.
  /// [password] the kept password, if any.
  /// [myJDownloader] the kept My.JDownloader secrets, if any.
  const new({required this.profile, this.password, this.myJDownloader});

  /// The server profile.
  final ServerProfile profile;

  /// The kept password, if any.
  final String? password;

  /// The kept My.JDownloader secrets, if any.
  final MyJDownloaderSecrets? myJDownloader;
}

/// A code that does not open a transfer: mistyped, or from another one.
final class WrongTransferCode implements Exception {
  /// Creates the error.
  const new();
}

/// Moves servers with their secrets to another device in the text of a QR
/// code, encrypted with a one-time code that is typed on that device.
///
/// The text is `PEERCAT1:` and Base32 of: a version byte, the PBKDF2
/// iterations, a salt, a nonce and the AES-GCM sealed, zlib-packed JSON. Its
/// letters and digits fit the QR code's denser alphanumeric mode.
abstract final class ServerTransfer {
  static const _prefix = 'PEERCAT1:';
  static const _version = 1;

  // Without 0, 1, I and O, which are easily mistaken for each other.
  static const _codeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static const _base32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// The PBKDF2 iterations that make guessing a code slow.
  static const iterations = 100000;

  // A text may ask for far more work than any sender would, which keeps a
  // core of the phone busy even after the dialog is cancelled.
  static const int _mostIterations = 10 * iterations;

  /// Whether a scanned text is a transfer.
  ///
  /// [text] the text.
  static bool isTransfer(String text) => text.startsWith(_prefix);

  /// Returns a new one-time code: eight characters, about 40 bits.
  ///
  /// [random] the source of randomness; tests replace it.
  static String newCode([Random? random]) {
    final source = random ?? Random.secure();
    final characters = [
      for (var i = 0; i < 8; i++)
        _codeAlphabet[source.nextInt(_codeAlphabet.length)],
    ];
    return '${characters.take(4).join()}-${characters.skip(4).join()}';
  }

  /// Returns the text of a QR code that carries servers.
  ///
  /// [servers] the servers.
  /// [code] the one-time code that encrypts them.
  /// [rounds] the PBKDF2 iterations.
  /// [random] the source of the salt and nonce; tests replace it.
  static String encode(
    List<TransferredServer> servers,
    String code, {
    int rounds = iterations,
    Random? random,
  }) {
    final source = random ?? Random.secure();
    Uint8List bytes(int count) => Uint8List.fromList([
      for (var i = 0; i < count; i++) source.nextInt(256),
    ]);
    final salt = bytes(16);
    final nonce = bytes(12);
    final plain = ZLibCodec(level: 9).encode(
      utf8.encode(jsonEncode([for (final server in servers) _toJson(server)])),
    );
    final sealed = _cipher(
      encrypt: true,
      key: _key(code, salt, rounds),
      nonce: nonce,
    ).process(Uint8List.fromList(plain));
    final header = ByteData(5)
      ..setUint8(0, _version)
      ..setUint32(1, rounds);
    return _prefix +
        _toBase32([
          ...header.buffer.asUint8List(),
          ...salt,
          ...nonce,
          ...sealed,
        ]);
  }

  /// Reads the servers of a QR code's text.
  ///
  /// [text] the text.
  /// [code] the one-time code shown beside the QR code.
  /// Throws [FormatException] for a text that is no transfer of this version
  /// and [WrongTransferCode] for a code that does not open it.
  static List<TransferredServer> decode(String text, String code) {
    if (!isTransfer(text)) throw const FormatException('Not a transfer');
    final bytes = _fromBase32(text.substring(_prefix.length));
    if (bytes.length < 5 + 16 + 12 + 16) {
      throw const FormatException('Too short');
    }
    final header = ByteData.sublistView(bytes, 0, 5);
    final rounds = header.getUint32(1);
    if (header.getUint8(0) != _version ||
        rounds < 1 ||
        rounds > _mostIterations) {
      throw const FormatException('Another version');
    }
    final salt = bytes.sublist(5, 21);
    final nonce = bytes.sublist(21, 33);
    final Uint8List plain;
    try {
      plain = _cipher(
        encrypt: false,
        key: _key(code, salt, rounds),
        nonce: nonce,
      ).process(bytes.sublist(33));
    } on InvalidCipherTextException {
      throw const WrongTransferCode();
    }
    final json = jsonDecode(utf8.decode(ZLibCodec().decode(plain)));
    if (json is! List) throw const FormatException('No servers');
    return [
      for (final entry in json)
        if (entry is Map<String, Object?>) ?_fromJson(entry),
    ];
  }

  /// Returns a server's profile as another device can use it: without the
  /// addresses of this device itself, which there lead to that device; null
  /// when no other address is left.
  ///
  /// [profile] the profile.
  static ServerProfile? forAnotherDevice(ServerProfile profile) =>
      switch (profile.connection) {
        TransmissionConnection(
          :final addresses,
          :final username,
          :final pinnedCertificate,
        ) =>
          switch ([
            for (final address in addresses)
              if (!isLoopback(address.host)) address,
          ]) {
            [] => null,
            final others => profile.copyWith(
              connection: TransmissionConnection(
                addresses: others,
                username: username,
                pinnedCertificate: pinnedCertificate,
              ),
            ),
          },
        JDownloaderLocalConnection(:final address)
            when isLoopback(address.host) =>
          null,
        _ => profile,
      };

  static Map<String, Object?> _toJson(TransferredServer server) => {
    // Paths on this computer mean nothing on another device.
    'profile': profileToJson(server.profile)..remove('pathMappings'),
    'password': ?server.password,
    'myJDownloader': ?server.myJDownloader?.toJson(),
  };

  static TransferredServer? _fromJson(Map<String, Object?> json) {
    final profile = switch (json['profile']) {
      final Map<String, Object?> profile => profileFromJson(profile),
      _ => null,
    };
    if (profile == null) return null;
    return TransferredServer(
      profile: profile,
      password: json['password'] as String?,
      myJDownloader: switch (json['myJDownloader']) {
        final Map<String, Object?> secrets => MyJDownloaderSecrets.fromJson(
          secrets,
        ),
        _ => null,
      },
    );
  }

  // Typing is forgiving: case, spaces and the dash do not count.
  static Uint8List _key(String code, Uint8List salt, int rounds) {
    final typed = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, rounds, 32));
    return derivator.process(Uint8List.fromList(utf8.encode(typed)));
  }

  static GCMBlockCipher _cipher({
    required bool encrypt,
    required Uint8List key,
    required Uint8List nonce,
  }) => GCMBlockCipher(
    AESEngine(),
  )..init(encrypt, AEADParameters(KeyParameter(key), 128, nonce, Uint8List(0)));

  static String _toBase32(List<int> bytes) {
    final out = StringBuffer();
    var buffer = 0;
    var bits = 0;
    for (final byte in bytes) {
      buffer = (buffer << 8) | byte;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        out.write(_base32[(buffer >> bits) & 31]);
      }
      buffer &= (1 << bits) - 1;
    }
    if (bits > 0) out.write(_base32[(buffer << (5 - bits)) & 31]);
    return out.toString();
  }

  static Uint8List _fromBase32(String text) {
    final out = BytesBuilder();
    var buffer = 0;
    var bits = 0;
    for (final character in text.split('')) {
      final value = _base32.indexOf(character);
      if (value < 0) throw const FormatException('Not Base32');
      buffer = (buffer << 5) | value;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.addByte((buffer >> bits) & 0xff);
      }
      buffer &= (1 << bits) - 1;
    }
    return out.takeBytes();
  }
}
