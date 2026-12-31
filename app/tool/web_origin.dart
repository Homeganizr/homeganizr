// One web origin on this computer for the Flutter app and the API, for development and for trying a release build.
//
// The app and the API must share an origin: the session cookie belongs to it, and the server compares the browser's
// `Origin` with `Host` on every write and on the WebSocket handshake. This proxy passes both headers on as the browser
// sent them, so that check means the same here as in production.
//
// It listens on loopback only. It forwards to the addresses given at start-up only, never to one that a request names.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

/// Paths that the Homeganizr server answers. Everything else belongs to the app.
const serverPaths = ['/api', '/mcp', '/mcp-setup.md', '/oauth', '/.well-known'];

const _loopbackNames = {'localhost', '127.0.0.1', '::1', '[::1]'};

/// Headers about one connection, which a proxy does not pass on (RFC 9110, section 7.6.1).
const _connectionHeaders = {
  'connection',
  'keep-alive',
  'proxy-connection',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
};

typedef AppHandler = Future<void> Function(HttpRequest request);

class WebOrigin {
  WebOrigin._(this._servers, this._backend, this._app, this._client) {
    for (final server in _servers) {
      server.listen((request) => unawaited(_handle(request)));
    }
  }

  /// Listens on [port] of the loopback addresses. [backend] is the Homeganizr server.
  static Future<WebOrigin> start({
    required int port,
    required Uri backend,
    required AppHandler Function(HttpClient client) app,
  }) async {
    final v4 = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    final servers = [v4];
    // A browser may try ::1 first for `localhost`. Some machines have no IPv6.
    try {
      servers.add(await HttpServer.bind(InternetAddress.loopbackIPv6, v4.port));
    } on SocketException catch (error) {
      stderr.writeln('Not listening on ::1: ${error.message}');
    }
    final client = HttpClient()..autoUncompress = false;
    return WebOrigin._(servers, backend, app(client), client);
  }

  final List<HttpServer> _servers;
  final Uri _backend;
  final AppHandler _app;
  final HttpClient _client;

  int get port => _servers.first.port;
  List<InternetAddress> get addresses => [for (final server in _servers) server.address];

  Future<void> close() async {
    _client.close(force: true);
    await Future.wait([for (final server in _servers) server.close(force: true)]);
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      // A page of another site can point its own name at 127.0.0.1. Its requests name that site in Host.
      if (!_loopbackNames.contains(request.headers.host)) {
        await _answer(request, HttpStatus.forbidden, 'This address answers to localhost only.');
      } else if (serverPaths.any((path) => request.uri.path == path || request.uri.path.startsWith('$path/'))) {
        await forward(request, _backend, _client);
      } else {
        await _app(request);
      }
    } on Exception {
      // The other side went away, or the browser did. There may be nobody left to tell.
      try {
        await _answer(request, HttpStatus.badGateway, 'No answer. Is `mise run dev` running?');
      } on Object {
        // The answer had started already.
      }
    }
  }
}

Future<void> _answer(HttpRequest request, int status, String text) {
  request.response
    ..statusCode = status
    ..headers.contentType = ContentType.text
    ..write(text);
  return request.response.close();
}

/// Sends [request] to [target] and gives its answer back, a WebSocket included.
Future<void> forward(HttpRequest request, Uri target, HttpClient client) async {
  final upgrade = request.headers.value(HttpHeaders.upgradeHeader);
  final outgoing = await client.openUrl(
    request.method,
    target.replace(path: request.uri.path, query: request.uri.hasQuery ? request.uri.query : null),
  );
  outgoing
    ..followRedirects = false
    // -1 is "unknown": right for a chunked body, wrong for no body, where Dart would send an empty chunk. A WebSocket
    // server takes that chunk for a broken message.
    ..contentLength = request.headers.chunkedTransferEncoding ? -1 : max(request.contentLength, 0);
  // Dart adds these by itself. Only what the browser sent goes on.
  outgoing.headers
    ..removeAll(HttpHeaders.userAgentHeader)
    ..removeAll(HttpHeaders.acceptEncodingHeader);
  _copyHeaders(request.headers, outgoing.headers);
  if (upgrade != null) {
    outgoing.headers
      ..set(HttpHeaders.connectionHeader, 'Upgrade')
      ..set(HttpHeaders.upgradeHeader, upgrade);
  }
  await outgoing.addStream(request);
  final answer = await outgoing.close();

  final response = request.response
    ..statusCode = answer.statusCode
    ..reasonPhrase = answer.reasonPhrase
    ..contentLength = answer.contentLength;
  _copyHeaders(answer.headers, response.headers);

  if (answer.statusCode == HttpStatus.switchingProtocols) {
    response.headers
      ..set(HttpHeaders.connectionHeader, 'Upgrade')
      ..set(HttpHeaders.upgradeHeader, answer.headers.value(HttpHeaders.upgradeHeader) ?? upgrade ?? '');
    final server = await answer.detachSocket();
    final browser = await response.detachSocket();
    _join(server, browser);
    return;
  }
  // These answers have no body. Dart would still end a body of unknown length with an empty chunk.
  if (_hasNoBody(request, answer.statusCode)) {
    if (answer.contentLength < 0) response.headers.chunkedTransferEncoding = false;
    await answer.drain<void>();
    return response.close();
  }
  // Without this, a streamed answer waits for a full buffer.
  response.bufferOutput = false;
  await response.addStream(answer);
  await response.close();
}

bool _hasNoBody(HttpRequest request, int status) =>
    request.method == 'HEAD' || status == HttpStatus.noContent || status == HttpStatus.notModified;

void _copyHeaders(HttpHeaders from, HttpHeaders to) {
  from.forEach((name, values) {
    if (_connectionHeaders.contains(name) || name == HttpHeaders.contentLengthHeader) return;
    to.removeAll(name);
    for (final value in values) {
      to.add(name, value);
    }
  });
}

/// Passes bytes both ways until one side ends.
void _join(Socket a, Socket b) {
  void end() {
    a.destroy();
    b.destroy();
  }

  for (final (from, to) in [(a, b), (b, a)]) {
    unawaited(from.cast<List<int>>().pipe(to).then((_) => end(), onError: (_) => end()));
  }
}

const _types = {
  'html': 'text/html; charset=utf-8',
  'js': 'text/javascript; charset=utf-8',
  'mjs': 'text/javascript; charset=utf-8',
  'json': 'application/json; charset=utf-8',
  'wasm': 'application/wasm',
  'css': 'text/css; charset=utf-8',
  'svg': 'image/svg+xml',
  'png': 'image/png',
  'ttf': 'font/ttf',
  'otf': 'font/otf',
  'woff2': 'font/woff2',
  'txt': 'text/plain; charset=utf-8',
};

/// The files that a web server is usually set to compress. The pictures are compressed already.
const _compressed = {'html', 'js', 'mjs', 'json', 'wasm', 'css', 'svg', 'ttf', 'otf', 'txt'};

/// The gzip form of the files of a build, made once for each file and kept in memory.
class GzipFiles {
  final Map<String, ({DateTime modified, Future<Uint8List> bytes})> _made = {};

  /// Compresses the files of [build] that a browser can ask for, so that no visitor waits for it.
  Future<void> prepare(Directory build) async {
    final root = build.resolveSymbolicLinksSync();
    for (final file in Directory(root).listSync(recursive: true).whereType<File>()) {
      if (_compressed.contains(_extension(file))) await of(file);
    }
  }

  /// Another isolate does the work: this one goes on answering. A new build of the same file is compressed again.
  Future<Uint8List> of(File file) {
    final path = file.path;
    final modified = file.lastModifiedSync();
    final made = _made[path];
    if (made != null && made.modified == modified) return made.bytes;
    final bytes = Isolate.run(() => Uint8List.fromList(gzip.encode(File(path).readAsBytesSync())));
    _made[path] = (modified: modified, bytes: bytes);
    return bytes;
  }
}

bool _acceptsGzip(HttpRequest request) => (request.headers[HttpHeaders.acceptEncodingHeader] ?? const [])
    .expand((value) => value.split(','))
    .any((name) => name.trim().toLowerCase() == 'gzip');

String _extension(File file) => file.path.split('.').last;

/// Serves the files of a web build. An address that is no file is a screen of the app: it gets index.html.
///
/// The files are compressed, and each has an ETag, as from a real server: load times measured here mean something.
AppHandler serveBuild(Directory build, {GzipFiles? files}) {
  final root = build.resolveSymbolicLinksSync();
  final zipped = files ?? GzipFiles();
  return (request) async {
    final List<String> segments;
    try {
      segments = request.uri.pathSegments;
    } on FormatException {
      // `/%FF` stands for no text, so it is no file. The app knows what to do with it.
      return _send(request, File('$root/index.html'), zipped);
    }
    if (segments.any((s) => s == '..' || s.contains('/') || s.contains(r'\') || s.contains('\u0000'))) {
      return _answer(request, HttpStatus.badRequest, 'Bad address.');
    }
    var file = File([root, ...segments].join('/'));
    if (segments.isEmpty || !file.existsSync()) {
      if (segments.isNotEmpty && segments.last.contains('.')) {
        return _answer(request, HttpStatus.notFound, 'Not found.');
      }
      file = File('$root/index.html');
    }
    return _send(request, file, zipped);
  };
}

Future<void> _send(HttpRequest request, File file, GzipFiles zipped) async {
  final compressible = _compressed.contains(_extension(file));
  final gzipped = compressible && _acceptsGzip(request);
  final stat = file.statSync();
  final etag = '"${stat.size}-${stat.modified.microsecondsSinceEpoch}${gzipped ? '-gzip' : ''}"';
  final response = request.response
    ..headers.set(HttpHeaders.contentTypeHeader, _types[_extension(file)] ?? 'application/octet-stream')
    // Ask each time: the next build has the same file names.
    ..headers.set(HttpHeaders.cacheControlHeader, 'no-cache')
    ..headers.set(HttpHeaders.etagHeader, etag);
  if (compressible) response.headers.set(HttpHeaders.varyHeader, HttpHeaders.acceptEncodingHeader);
  if (request.headers.value(HttpHeaders.ifNoneMatchHeader) == etag) {
    response.statusCode = HttpStatus.notModified;
    return response.close();
  }
  if (gzipped) {
    final bytes = await zipped.of(file);
    response
      ..headers.set(HttpHeaders.contentEncodingHeader, 'gzip')
      ..contentLength = bytes.length;
    if (request.method != 'HEAD') response.add(bytes);
  } else {
    response.contentLength = stat.size;
    if (request.method != 'HEAD') await response.addStream(file.openRead());
  }
  return response.close();
}
