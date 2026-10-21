import 'package:flutter_test/flutter_test.dart';
import 'package:peercat/clients/download_client.dart';
import 'package:peercat/clients/http/server_http.dart';
import 'package:peercat/clients/jdownloader/jdownloader_transport.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_crypto.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_secrets.dart';
import 'package:peercat/clients/jdownloader/my_jdownloader_session.dart';

import 'support/fake_my_jdownloader.dart';

final String _appKey = clientIdentifier(version: '1.0.0', os: 'windows');

const _email = 'Cat.Tester@Example.org';
const _password = 'claws-42';

void main() {
  late FakeMyJDownloader server;

  setUp(() {
    server = FakeMyJDownloader(email: _email, password: _password);
  });

  Future<MyJDownloaderSession> signedIn({
    bool keepLoginSecret = true,
    void Function(MyJDownloaderSecrets)? onSecretsChanged,
  }) async {
    final signIn = await MyJDownloaderSession.signIn(
      email: _email,
      password: _password,
      appKey: _appKey,
      keepLoginSecret: keepLoginSecret,
      relay: server.http(),
    );
    return MyJDownloaderSession(
      signIn.secrets,
      appKey: _appKey,
      relay: server.http(),
      onSecretsChanged: onSecretsChanged,
    );
  }

  Future<Object?> call(MyJDownloaderSession session, String path) =>
      session.callDevice(session.relay, server.deviceId, path, const []);

  Future<Object?> ping(MyJDownloaderSession session) =>
      call(session, '/device/ping');

  group('signIn', () {
    test('keeps derived secrets and the session, never the password', () async {
      final signIn = await MyJDownloaderSession.signIn(
        email: _email,
        password: _password,
        appKey: _appKey,
        relay: server.http(),
      );

      final secrets = signIn.secrets;
      expect(secrets.email, 'cat.tester@example.org');
      expect(secrets.loginSecret, loginSecretOf(_email, _password));
      expect(secrets.deviceSecret, deviceSecretOf(_email, _password));
      expect(secrets.sessionToken, server.session);
      expect(
        secrets.serverToken,
        sessionKeyOf(secrets.loginSecret!, server.session!),
      );
      expect(secrets.toJson().values, isNot(contains(_password)));
      expect(signIn.devices.single.id, server.deviceId);
      expect(signIn.devices.single.name, 'JDownloader@desk');
    });

    test('names Peercat, its version and system in a query signed exactly '
        'as sent, and reads the name back as the server keeps it', () async {
      final signIn = await MyJDownloaderSession.signIn(
        email: _email,
        password: _password,
        appKey: _appKey,
        relay: server.http(),
      );
      final connect = server.queries.first;
      final rid = Uri.parse(connect).queryParameters['rid'];
      final signed =
          '/my/connect?email=cat.tester%40example.org'
          '&appkey=Peercat%2F1.0.0%20(Windows)&rid=$rid';
      final signature = signatureOf(loginSecretOf(_email, _password), signed);

      expect(connect, '$signed&signature=$signature');
      expect(server.appKey, 'Peercat/1.0.0 (Windows)');

      final session = MyJDownloaderSession(
        signIn.secrets,
        appKey: _appKey,
        relay: server.http(),
      );
      server.sessionExpired = true;
      expect(await session.appKeyOnServer(), 'peercat/1.0.0 (windows)');
      expect(
        server.queries.where((query) => query.startsWith('/my/reconnect?')),
        [startsWith('/my/reconnect?appkey=Peercat%2F1.0.0%20(Windows)&')],
      );
    });

    test('in tokens-only mode drops the login secret', () async {
      final signIn = await MyJDownloaderSession.signIn(
        email: _email,
        password: _password,
        appKey: _appKey,
        keepLoginSecret: false,
        relay: server.http(),
      );

      expect(signIn.secrets.loginSecret, isNull);
      expect(signIn.secrets.toJson(), isNot(contains('loginSecret')));
    });

    test('reports a wrong password as unauthorized', () async {
      final wrong = FakeMyJDownloader(email: 'other@example.org', password: '');

      await expectLater(
        MyJDownloaderSession.signIn(
          email: _email,
          password: _password,
          appKey: _appKey,
          relay: wrong.http(),
        ),
        throwsA(isA<Unauthorized>()),
      );
    });

    test('reports what the server refuses besides the password', () async {
      server.serverError = (401, 'ERROR_EMAIL_NOT_CONFIRMED');

      await expectLater(
        MyJDownloaderSession.signIn(
          email: _email,
          password: _password,
          appKey: _appKey,
          relay: server.http(),
        ),
        throwsA(
          isA<ServerError>().having(
            (error) => error.message,
            'message',
            'ERROR_EMAIL_NOT_CONFIRMED',
          ),
        ),
      );
    });
  });

  group('callDevice', () {
    test('sends each parameter as JSON text, encrypted with the device key, '
        'and returns the answer', () async {
      server.device = (path, params) => {'path': path, 'params': params};
      final session = await signedIn();

      final answer = await session.callDevice(
        session.relay,
        server.deviceId,
        '/downloadsV2/setEnabled',
        [
          false,
          [1792450320101],
          <int>[],
        ],
      );

      expect(answer, {
        'path': '/downloadsV2/setEnabled',
        'params': [
          false,
          [1792450320101],
          <int>[],
        ],
      });
      final request = server.deviceRequests.single;
      expect(request['params'], ['false', '[1792450320101]', '[]']);
      expect(request['apiVer'], 1);
    });

    test(
      'renews an expired session with the regain token and retries once',
      () async {
        final stored = <MyJDownloaderSecrets>[];
        final session = await signedIn(onSecretsChanged: stored.add);
        final old = session.secrets;
        server.sessionExpired = true;

        expect(await ping(session), isTrue);

        expect(
          server.calls.where((path) => path == '/my/reconnect'),
          hasLength(1),
        );
        expect(
          server.calls.where((path) => path == '/my/connect'),
          hasLength(1),
        );
        final renewed = stored.single;
        expect(renewed.sessionToken, server.session);
        expect(renewed.sessionToken, isNot(old.sessionToken));
        expect(
          renewed.serverToken,
          sessionKeyOf(old.serverToken, renewed.sessionToken),
          reason: 'the server key chains from the previous one',
        );
        expect(renewed.loginSecret, old.loginSecret);
        expect(session.secrets, same(renewed));
      },
    );

    test('treats a bare 407 as an expired session', () async {
      final session = await signedIn();
      server.answer407 = true;

      expect(await ping(session), isTrue);
      expect(server.calls, contains('/my/reconnect'));
    });

    test('renews once for calls that fail together', () async {
      final stored = <MyJDownloaderSecrets>[];
      final session = await signedIn(onSecretsChanged: stored.add);
      server.sessionExpired = true;

      await Future.wait([ping(session), ping(session), ping(session)]);

      expect(stored, hasLength(1));
      expect(
        server.calls.where((path) => path == '/my/reconnect'),
        hasLength(1),
      );
    });

    test(
      'signs in again with the login secret when the regain token expired',
      () async {
        final stored = <MyJDownloaderSecrets>[];
        final session = await signedIn(onSecretsChanged: stored.add);
        server
          ..sessionExpired = true
          ..regainExpired = true;

        expect(await ping(session), isTrue);

        expect(
          server.calls.where((path) => path == '/my/connect'),
          hasLength(2),
        );
        expect(stored.single.sessionToken, server.session);
      },
    );

    test(
      'asks for the password when only tokens are kept and they expired',
      () async {
        final session = await signedIn(keepLoginSecret: false);
        server
          ..sessionExpired = true
          ..regainExpired = true;

        await expectLater(ping(session), throwsA(isA<Unauthorized>()));
        expect(
          server.calls.where((path) => path == '/my/connect'),
          hasLength(1),
        );
      },
    );

    test('maps the relay errors to failures', () async {
      final session = await signedIn();

      server.serverError = (504, 'OFFLINE');
      await expectLater(ping(session), throwsA(isA<Unreachable>()));
      server.serverError = (403, 'AUTH_FAILED');
      await expectLater(ping(session), throwsA(isA<Unauthorized>()));
      server.serverError = (429, 'TOO_MANY_REQUESTS');
      await expectLater(
        ping(session),
        throwsA(
          isA<RateLimited>().having(
            (failure) => failure.retryAfter,
            'retryAfter',
            const Duration(seconds: 30),
          ),
        ),
      );
      server.serverError = (503, 'OVERLOAD');
      await expectLater(ping(session), throwsA(isA<RateLimited>()));
    });

    test('decrypts the errors the device reports', () async {
      server.device = (_, _) => throw FakeDeviceError(404, 'FILE_NOT_FOUND');
      final session = await signedIn();

      await expectLater(
        ping(session),
        throwsA(isA<JdError>().having((e) => e.type, 'type', 'FILE_NOT_FOUND')),
      );
    });

    test('repeats a read once when the relay closed the connection under '
        'it', () async {
      final session = await signedIn();
      server.closedConnections = 1;

      expect(await call(session, '/downloadsV2/queryLinks'), isTrue);
      expect(server.closedConnections, 0);
      expect(server.deviceRequests, hasLength(1));
    });

    test('never repeats a change, which the device may have carried out '
        'before the connection closed', () async {
      final session = await signedIn();
      server.closedConnections = 1;

      await expectLater(
        call(session, '/downloadsV2/forceDownload'),
        throwsA(isA<Unreachable>()),
      );
      expect(server.deviceRequests, isEmpty);
    });

    test('reports Unreachable when the repeated read finds its connection '
        'closed too', () async {
      final session = await signedIn();
      server.closedConnections = 2;

      await expectLater(
        call(session, '/downloadsV2/queryLinks'),
        throwsA(isA<Unreachable>()),
      );
      expect(server.closedConnections, 0);
    });
  });

  test('stored secrets resume the session', () async {
    final session = await signedIn();
    final restored = MyJDownloaderSecrets.fromJson(session.secrets.toJson());

    final resumed = MyJDownloaderSession(
      restored,
      appKey: _appKey,
      relay: server.http(),
    );

    expect(await ping(resumed), isTrue);
    expect(restored.deviceToken, session.secrets.deviceToken);
  });
}
