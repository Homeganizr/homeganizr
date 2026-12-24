import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'keepalive.dart' show isToOutlivePage;

/// dio sends with `XMLHttpRequest`, which the browser gives up with the page. Only `fetch` knows `keepalive`.
@JS('fetch')
external JSPromise<_Response> _fetch(String url, _Request request);

extension type _Request._(JSObject _) implements JSObject {
  external factory _Request({String method, _Headers headers, JSUint8Array? body, bool keepalive, JSObject signal});
}

@JS('Headers')
extension type _Headers._(JSObject _) implements JSObject {
  external _Headers();
  external void set(String name, String value);
  external void forEach(JSFunction callback);
}

extension type _Response._(JSObject _) implements JSObject {
  external int get status;
  external String get statusText;
  external _Headers get headers;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

@JS('AbortController')
extension type _AbortController._(JSObject _) implements JSObject {
  external _AbortController();
  external JSObject get signal;
  external void abort();
}

HttpClientAdapter withKeepalive(HttpClientAdapter usual) => _KeepaliveAdapter(usual);

class _KeepaliveAdapter implements HttpClientAdapter {
  _KeepaliveAdapter(this._usual);

  final HttpClientAdapter _usual;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancelled) async {
    if (!isToOutlivePage(options)) return _usual.fetch(options, body, cancelled);
    // Nothing here waits for more than a microtask before the request goes: a closing page runs nothing later.
    final bytes = BytesBuilder(copy: false);
    if (body != null) await body.forEach(bytes.add);
    final headers = _Headers();
    options.headers.forEach((name, value) {
      // The browser writes this one itself.
      if (value != null && name.toLowerCase() != Headers.contentLengthHeader) headers.set(name, '$value');
    });
    final abort = _AbortController();
    unawaited(cancelled?.then((_) => abort.abort()));
    try {
      final response = await _fetch(
        '${options.uri}',
        _Request(
          method: options.method,
          headers: headers,
          body: body == null ? null : bytes.takeBytes().toJS,
          keepalive: true,
          signal: abort.signal,
        ),
      ).toDart;
      final answer = await response.arrayBuffer().toDart;
      final answered = <String, List<String>>{};
      response.headers.forEach(
        ((JSString value, JSString name) {
          answered[name.toDart] = [value.toDart];
        }).toJS,
      );
      return ResponseBody.fromBytes(
        answer.toDart.asUint8List(),
        response.status,
        headers: answered,
        statusMessage: response.statusText,
      );
    } on Object {
      throw DioException.connectionError(requestOptions: options, reason: 'the request brought no answer');
    }
  }

  @override
  void close({bool force = false}) => _usual.close(force: force);
}
