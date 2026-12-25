import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/server/server_check.dart';
import 'package:homeganizr/core/server/server_check_other.dart';

void main() {
  /// What the check says about a server that answers with [answer]. It also gives the requests that came.
  Future<(ServerAnswer, List<HttpRequest>)> check(FutureOr<void> Function(HttpRequest request) answer) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <HttpRequest>[];
    server.listen((request) async {
      requests.add(request);
      try {
        await answer(request);
        await request.response.close();
      } on Object {
        // The check has gone away.
      }
    });
    final said = await checkServer('http://127.0.0.1:${server.port}', patience: const Duration(milliseconds: 500));
    return (said, requests);
  }

  void Function(HttpRequest) say(int status, String body) =>
      (request) => request.response
        ..statusCode = status
        ..write(body);

  for (final (name, answer, expected) in [
    ('a server', say(401, '{"code":"not_signed_in","message":"Sign in."}'), ServerAnswer.ready),
    ('a page', say(200, '<!DOCTYPE html>'), ServerAnswer.other),
    ('another refusal', say(401, '{"code":"unauthorized"}'), ServerAnswer.other),
    ('a list', say(401, '[]'), ServerAnswer.other),
    ('nothing at that path', say(404, '{"code":"not_signed_in"}'), ServerAnswer.other),
    ('a sign-in in front of it', say(401, ''), ServerAnswer.other),
    ('a server that starts', say(503, '{"code":"unavailable"}'), ServerAnswer.notReady),
    ('a proxy without its server', say(502, ''), ServerAnswer.notReady),
    ('a large answer', say(401, '{"code":"not_signed_in","more":"${'x' * 5000}"}'), ServerAnswer.other),
  ]) {
    test('$name is ${expected.name}', () async => expect((await check(answer)).$1, expected));
  }

  test('a redirect is not followed', () async {
    final (said, requests) = await check((request) => request.response.redirect(Uri.parse('/other')));
    expect(said, ServerAnswer.elsewhere);
    expect(requests, hasLength(1));
  });

  test('an answer without an end is given up', () async {
    final (said, _) = await check((request) async {
      request.response
        ..statusCode = 401
        ..write('{');
      await request.response.flush();
      await Completer<void>().future;
    });
    expect(said, ServerAnswer.none);
  });

  test('it asks the public address, as the app, without a cookie or an origin', () async {
    final (_, requests) = await check((request) {
      request.response.headers.add('set-cookie', 'homeganizr_session=secret; Path=/');
      say(401, '{"code":"not_signed_in"}')(request);
    });
    final request = requests.single;
    expect(request.method, 'GET');
    expect('${request.uri}', '/api/v1/me');
    expect(request.headers.value('user-agent'), startsWith('Homeganizr/'));
    expect(request.headers.value('cookie'), isNull);
    expect(request.headers.value('origin'), isNull);
  });

  test('nobody there is none', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();
    expect(await checkServer('http://127.0.0.1:$port'), ServerAnswer.none);
  });

  test('a port that speaks no https is none', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) => unawaited(request.response.close()));
    expect(await checkServer('https://127.0.0.1:${server.port}'), ServerAnswer.none);
  });

  group('with https', () {
    late HttpServer server;
    late String certificate;
    setUpAll(() async {
      // Made for this run, so that no key is in the repository.
      final folder = await Directory.systemTemp.createTemp('homeganizr-check');
      addTearDown(() => folder.delete(recursive: true));
      certificate = '${folder.path}/cert.pem';
      final key = '${folder.path}/key.pem';
      final made = await Process.run('openssl', [
        'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2', '-subj', '/CN=localhost', //
        '-addext',
        'subjectAltName=DNS:localhost',
        '-addext',
        'extendedKeyUsage=serverAuth',
        '-keyout',
        key,
        '-out',
        certificate,
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        SecurityContext()
          ..useCertificateChain(certificate)
          ..usePrivateKey(key),
      );
      server.listen((request) {
        request.response
          ..statusCode = 401
          ..write(jsonEncode({'code': 'not_signed_in'}));
        unawaited(request.response.close());
      }, onError: (Object _) {});
      certificate = await File(certificate).readAsString();
    });
    tearDownAll(() => server.close(force: true));

    test('a certificate that nobody trusts is untrusted', () async {
      expect(await checkServer('https://localhost:${server.port}'), ServerAnswer.untrusted);
    });

    test('a trusted certificate is ready, but not for another name', () async {
      final trusted = SecurityContext()..setTrustedCertificatesBytes(utf8.encode(certificate));
      expect(await checkServer('https://localhost:${server.port}', trusted: trusted), ServerAnswer.ready);
      expect(await checkServer('https://127.0.0.1:${server.port}', trusted: trusted), ServerAnswer.untrusted);
    });
  });
}
