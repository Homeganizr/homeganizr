import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/web_origin.dart';

void main() {
  late HttpServer backend;
  late WebOrigin origin;
  late Directory build;
  final client = HttpClient();
  HttpHeaders? received;

  setUp(() async {
    received = null;
    backend = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    backend.listen((request) async {
      received = request.headers;
      if (request.uri.path == '/api/v1/live') {
        // The server's own rule: Origin has to match Host.
        if (request.headers.value('origin') != 'http://${request.headers.value('host')}') {
          request.response.statusCode = 403;
          return request.response.close();
        }
        final socket = await WebSocketTransformer.upgrade(request)
          ..add('hello');
        socket.listen(socket.add, onDone: socket.close);
        return;
      }
      final body = await utf8.decodeStream(request);
      request.response.headers.add('set-cookie', 'a=1');
      request.response.headers.add('set-cookie', 'b=2');
      request.response.write('${request.method} ${request.uri} $body');
      await request.response.close();
    });
    build = Directory.systemTemp.createTempSync('web_origin_test');
    File('${build.path}/index.html').writeAsStringSync('the app');
    File('${build.path}/main.js').writeAsStringSync('code');
    origin = await WebOrigin.start(
      port: 0,
      backend: Uri.parse('http://127.0.0.1:${backend.port}'),
      app: (_) => serveBuild(build),
    );
  });

  tearDown(() async {
    await origin.close();
    await backend.close(force: true);
    build.deleteSync(recursive: true);
  });

  Future<(HttpClientResponse, String)> send(
    String method,
    String path, {
    Map<String, String> headers = const {},
    String? body,
  }) async {
    final request = await client.openUrl(method, Uri.parse('http://127.0.0.1:${origin.port}$path'));
    headers.forEach(request.headers.set);
    if (body != null) request.write(body);
    final response = await request.close();
    return (response, await utf8.decodeStream(response));
  }

  test('listens on loopback only', () {
    expect(origin.addresses.every((address) => address.isLoopback), isTrue);
  });

  test('passes the page that tells an agent how to connect on to the server', () async {
    final (_, body) = await send('GET', '/mcp-setup.md');
    expect(body, 'GET /mcp-setup.md ');
  });

  test('passes the sign-in of an assistant and what it reads about it on to the server', () async {
    for (final path in ['/oauth/authorize', '/.well-known/oauth-protected-resource/mcp']) {
      final (_, body) = await send('GET', path);
      expect(body, 'GET $path ', reason: path);
    }
  });

  test('passes an API request on with the Host and Origin of the browser', () async {
    final (response, body) = await send(
      'POST',
      '/api/v1/session?x=1',
      headers: {'origin': 'https://other.example', 'sec-fetch-site': 'cross-site'},
      body: '{}',
    );
    expect(body, 'POST /api/v1/session?x=1 {}');
    expect(response.headers['set-cookie'], ['a=1', 'b=2']);
    expect(received!.value('host'), '127.0.0.1:${origin.port}');
    expect(received!.value('origin'), 'https://other.example');
    expect(received!.value('sec-fetch-site'), 'cross-site');
  });

  test('a WebSocket of its own origin passes in both directions', () async {
    final socket = await WebSocket.connect(
      'ws://127.0.0.1:${origin.port}/api/v1/live',
      headers: {'origin': 'http://127.0.0.1:${origin.port}'},
    );
    final messages = StreamIterator(socket);
    expect(await messages.moveNext(), isTrue);
    expect(messages.current, 'hello');
    socket.add('back');
    expect(await messages.moveNext(), isTrue);
    expect(messages.current, 'back');
    await socket.close();
  });

  test("the server's refusal of a WebSocket of another origin reaches the browser", () async {
    final (response, _) = await send(
      'GET',
      '/api/v1/live',
      headers: {
        'origin': 'https://other.example',
        'connection': 'Upgrade',
        'upgrade': 'websocket',
        'sec-websocket-version': '13',
        'sec-websocket-key': base64.encode(List.filled(16, 0)),
      },
    );
    expect(response.statusCode, 403);
  });

  test('refuses a name that is not this computer', () async {
    final (response, _) = await send('GET', '/api/v1/me', headers: {'host': 'other.example:${origin.port}'});
    expect(response.statusCode, 403);
    expect(received, isNull);
  });

  test('says so when the server does not run', () async {
    await backend.close(force: true);
    final (response, _) = await send('GET', '/api/v1/me');
    expect(response.statusCode, 502);
  });

  test('serves the files of the build, and index.html for the address of a screen', () async {
    expect((await send('GET', '/main.js')).$2, 'code');
    expect((await send('GET', '/')).$2, 'the app');
    expect((await send('GET', '/things/place/abc')).$2, 'the app');
    expect((await send('GET', '/missing.js')).$1.statusCode, 404);
    expect((await send('GET', '/things/%FF')).$2, 'the app');
    // Only a path of its own is the server's.
    expect((await send('GET', '/apiary')).$2, 'the app');
  });

  Future<(HttpClientResponse, List<int>)> raw(String path, Map<String, String> headers) async {
    final plain = HttpClient()..autoUncompress = false;
    addTearDown(plain.close);
    final request = await plain.getUrl(Uri.parse('http://127.0.0.1:${origin.port}$path'));
    request.headers.removeAll('accept-encoding');
    headers.forEach(request.headers.set);
    final response = await request.close();
    return (response, [for (final part in await response.toList()) ...part]);
  }

  test('compresses a file for a browser that accepts it, and a new build of the file again', () async {
    final code = 'code ' * 1000;
    final file = File('${build.path}/main.js')..writeAsStringSync(code);
    final (response, body) = await raw('/main.js', {'accept-encoding': 'gzip, deflate, br'});
    expect(response.headers.value('content-encoding'), 'gzip');
    expect(response.headers.value('vary'), 'accept-encoding');
    expect(response.contentLength, body.length);
    expect(body.length, lessThan(code.length ~/ 10));
    expect(utf8.decode(gzip.decode(body)), code);

    file
      ..writeAsStringSync('new')
      ..setLastModifiedSync(DateTime.now().add(const Duration(seconds: 5)));
    expect(utf8.decode(gzip.decode((await raw('/main.js', {'accept-encoding': 'gzip'})).$2)), 'new');
  });

  test('sends a file as it is to a client that does not accept gzip, and a picture to everyone', () async {
    final (plain, body) = await raw('/main.js', {});
    expect(plain.headers.value('content-encoding'), isNull);
    expect(utf8.decode(body), 'code');
    File('${build.path}/icon.png').writeAsStringSync('picture');
    final (picture, bytes) = await raw('/icon.png', {'accept-encoding': 'gzip'});
    expect(picture.headers.value('content-encoding'), isNull);
    expect(utf8.decode(bytes), 'picture');
  });

  test('does not send a file that the browser has already', () async {
    final (first, _) = await raw('/main.js', {'accept-encoding': 'gzip'});
    final etag = first.headers.value('etag')!;
    final (second, body) = await raw('/main.js', {'accept-encoding': 'gzip', 'if-none-match': etag});
    expect(second.statusCode, 304);
    expect(body, isEmpty);
    // The other form of the same file is another content.
    expect((await raw('/main.js', {'if-none-match': etag})).$1.statusCode, 200);
  });

  test('serves nothing from outside the build', () async {
    final secret = File('${build.parent.path}/web_origin_test_secret.txt')..writeAsStringSync('secret');
    addTearDown(secret.deleteSync);
    for (final path in ['/%2e%2e/web_origin_test_secret.txt', '/..%2fweb_origin_test_secret.txt']) {
      final (_, body) = await send('GET', path);
      expect(body, isNot(contains('secret')), reason: path);
    }
  });

  /// Everything that the proxy puts on the wire for one request, on a connection that stays open as a browser's does.
  /// A second request follows on it, and its answer marks the end of the first.
  Future<String> wire(String method, String path, {String headers = ''}) async {
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, origin.port);
    addTearDown(socket.destroy);
    String request(String method, String path, String headers) =>
        '$method $path HTTP/1.1\r\nHost: 127.0.0.1\r\n$headers\r\n';
    socket.write(request(method, path, headers) + request('GET', '/', 'Connection: close\r\n'));
    final all = await latin1.decodeStream(socket);
    return all.substring(0, all.lastIndexOf('HTTP/1.1 '));
  }

  /// What stands after the headers.
  String after(String answer) => answer.substring(answer.indexOf('\r\n\r\n') + 4);

  test('puts no byte after the headers of a 204, a 304 or an answer to HEAD', () async {
    // The Homeganizr server says no length with a 204 or a 304. Dart's own server always says one, so it cannot stand in.
    final plain = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(plain.close);
    plain.listen((socket) {
      socket.listen((bytes) {
        final path = latin1.decode(bytes).split(' ')[1];
        final status = path == '/api/v1/same' ? '304 Not Modified' : '204 No Content';
        final head = latin1.decode(bytes).startsWith('HEAD');
        socket.write('HTTP/1.1 ${head ? '200 OK\r\nContent-Length: 12' : status}\r\n\r\n');
      });
    });
    await origin.close();
    origin = await WebOrigin.start(
      port: 0,
      backend: Uri.parse('http://127.0.0.1:${plain.port}'),
      app: (_) => serveBuild(build),
    );
    for (final (method, path, status) in [
      ('DELETE', '/api/v1/nothing', 204),
      ('GET', '/api/v1/same', 304),
      ('HEAD', '/api/v1/me', 200),
      ('HEAD', '/main.js', 200),
      ('HEAD', '/', 200),
      ('HEAD', '/missing.js', 404),
    ]) {
      final answer = await wire(method, path);
      expect(answer, startsWith('HTTP/1.1 $status '), reason: '$method $path');
      expect(after(answer), isEmpty, reason: '$method $path');
    }
    final etag = RegExp('etag: (.*)\r').firstMatch(await wire('HEAD', '/main.js'))!.group(1)!;
    final same = await wire('GET', '/main.js', headers: 'If-None-Match: $etag\r\n');
    expect(same, startsWith('HTTP/1.1 304 '));
    expect(after(same), isEmpty);
  });
}
