import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';

/// Derives the secret that signs an account's requests to My.JDownloader.
///
/// [email] the account's e-mail address, in any letter case.
/// [password] the account's password.
Uint8List loginSecretOf(String email, String password) =>
    _secretOf(email, password, 'server');

/// Derives the secret the account's devices derive their keys from.
///
/// [email] the account's e-mail address, in any letter case.
/// [password] the account's password.
Uint8List deviceSecretOf(String email, String password) =>
    _secretOf(email, password, 'device');

/// Derives an encryption token for a session from a secret or, after a
/// reconnect, from the previous server token.
///
/// [base] the secret or the previous token.
/// [sessionToken] the session token in hexadecimal.
Uint8List sessionKeyOf(Uint8List base, String sessionToken) =>
    _sha256([...base, ..._bytesOfHex(sessionToken)]);

/// Signs the path and query of a request to My.JDownloader.
///
/// [key] the login secret before a session, the server token afterwards.
/// [pathAndQuery] exactly the string that is sent.
///
/// Returns the signature in lower-case hexadecimal.
String signatureOf(Uint8List key, String pathAndQuery) =>
    Hmac(sha256, key).convert(utf8.encode(pathAndQuery)).toString();

/// Encrypts a JSON text with AES-128-CBC and PKCS#7 padding.
///
/// [token] the 32-byte secret or token: its first half is the IV, its second
/// half the key.
/// [plain] the JSON text.
///
/// Returns the cipher text in Base64.
String encryptPayload(Uint8List token, String plain) {
  final bytes = utf8.encode(plain);
  final padding = _block - bytes.length % _block;
  return base64.encode(
    _cbc(token, [...bytes, ...List.filled(padding, padding)], encrypt: true),
  );
}

/// Decrypts a Base64 text encrypted the way [encryptPayload] does.
///
/// [token] the 32-byte secret or token it was encrypted with.
/// [body] the cipher text in Base64, possibly split over several lines.
///
/// Throws a [FormatException] when the body is not cipher text of [token].
String decryptPayload(Uint8List token, String body) {
  final cipher = base64.decode(body.replaceAll(RegExp(r'\s'), ''));
  if (cipher.isEmpty || cipher.length % _block != 0) {
    throw const FormatException('Not AES cipher text');
  }
  final plain = _cbc(token, cipher, encrypt: false);
  final padding = plain.last;
  if (padding < 1 ||
      padding > _block ||
      plain.skip(plain.length - padding).any((byte) => byte != padding)) {
    throw const FormatException('Not encrypted with this token');
  }
  return utf8.decode(plain.sublist(0, plain.length - padding));
}

const _block = 16;

Uint8List _secretOf(String email, String password, String domain) =>
    _sha256(utf8.encode('${email.trim().toLowerCase()}$password$domain'));

Uint8List _sha256(List<int> bytes) =>
    Uint8List.fromList(sha256.convert(bytes).bytes);

Uint8List _bytesOfHex(String hex) {
  if (hex.length.isOdd) throw FormatException('Odd length', hex);
  return Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}

Uint8List _cbc(Uint8List token, List<int> data, {required bool encrypt}) {
  final cipher = CBCBlockCipher(AESEngine())
    ..init(
      encrypt,
      ParametersWithIV(
        KeyParameter(token.sublist(_block)),
        token.sublist(0, _block),
      ),
    );
  final input = Uint8List.fromList(data);
  final output = Uint8List(input.length);
  for (var offset = 0; offset < input.length; offset += _block) {
    cipher.processBlock(input, offset, output, offset);
  }
  return output;
}
