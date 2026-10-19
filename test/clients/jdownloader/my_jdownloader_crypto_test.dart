import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_crypto.dart';

// Expected values come from .NET's SHA256, HMACSHA256 and Aes (CBC, PKCS7),
// computed for the same invented account and tokens.
const _email = '  Cat.Tester@Example.ORG ';
const _password = 'Paß wörter 42 ';
const _session = '5c7e2b9f0a1d4e8c3b6f9a2d5e8c1b4f7a0d3e6c';
const _renewedSession = 'a3f1c9e7b5d2086f4e1a7c3b9d5f2e8a6c0b4d17';

void main() {
  final loginSecret = _bytes(
    '7db00c86fb361b5732e3cbd1c5a261184c344382c5d6f022bc0df726597eda5f',
  );
  final deviceSecret = _bytes(
    '5f7051cf4b5fba03bac0d00b3a8941c41874e6d3680e73386c4a2c515bc6599a',
  );
  final serverToken = _bytes(
    '0790de328cf2341ea01905ae8c721a370c56027b4ab96876891261da0df5dbdc',
  );
  final deviceToken = _bytes(
    '4ca5cc47fbc6ae622762bfa440e0da0b9a19b765cb56e68f8e2d5c1131bc3c48',
  );

  test('derives the secrets from the lower-cased e-mail and the password as '
      'typed', () {
    expect(loginSecretOf(_email, _password), loginSecret);
    expect(deviceSecretOf(_email, _password), deviceSecret);
    expect(
      loginSecretOf(_email, _password.trim()),
      isNot(loginSecret),
      reason: 'the password is not trimmed',
    );
  });

  test('derives the session keys, chaining the server key on reconnect', () {
    expect(sessionKeyOf(loginSecret, _session), serverToken);
    expect(sessionKeyOf(deviceSecret, _session), deviceToken);
    expect(
      sessionKeyOf(serverToken, _renewedSession),
      _bytes(
        '309160e4b264e7509b5f63c101ab7ded860046aa6a2326ed296564561d617ac9',
      ),
    );
    expect(
      sessionKeyOf(deviceSecret, _renewedSession),
      _bytes(
        '0c9cbc416bee70f3952179d1f5a6d711149273718296b9960402492629020f3f',
      ),
    );
  });

  test('signs exactly the path and query that are sent', () {
    expect(
      signatureOf(
        loginSecret,
        '/my/connect?email=cat.tester%40example.org&appkey=peercat_1.0.0'
        '&rid=1792433638123',
      ),
      'd79ad380fc14296e3e277fc49c9cb0bbfe4bd33bb1646bb40a32b523ab65dbdc',
    );
  });

  test('encrypts with the first half of the token as IV and the second as '
      'key', () {
    expect(
      encryptPayload(
        deviceToken,
        '{"url":"/device/ping","params":[],"rid":1792433638124,"apiVer":1}',
      ),
      'PkLCWIHwKp3/TTd5xE320LwzCrouVyehvRU41GZHiGAqTz6zH2QhzIBR3OKKSlVPDsJjz5/F'
      'rBMWfoIotduUxZWc4owsKL3r741hb8BSGVA=',
    );
  });

  test('decrypts multi-byte text sent in Base64 split over lines', () {
    const chunked =
        'NlSRbS2JPvhm+DDFQPTnsbJjVjQsPG1m2H1Sa1WbAMXJf3hFwBrG0DIctSngia0A\r\n'
        'fcPzGWYTii6IyG8voGaNgylkFDj0b1u0Rgey3CrS8KI=\r\n';

    expect(
      decryptPayload(serverToken, chunked),
      '{"rid":1792433638124,"data":"Zielony kot żuje łodygę '
      '- sixteen bytes"}',
    );
  });

  test('round-trips texts of every padding length', () {
    for (var length = 0; length <= 33; length++) {
      final plain = 'x' * length;

      expect(
        decryptPayload(deviceToken, encryptPayload(deviceToken, plain)),
        plain,
      );
    }
  });

  test('rejects cipher text of another token instead of returning garbage', () {
    final cipher = encryptPayload(deviceToken, '{"rid":1,"data":true}');

    expect(() => decryptPayload(serverToken, cipher), throwsFormatException);
    expect(
      () => decryptPayload(serverToken, base64.encode([1, 2, 3])),
      throwsFormatException,
    );
  });
}

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);
