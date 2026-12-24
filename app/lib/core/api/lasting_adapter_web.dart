import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'lasting.dart';

/// Sends the requests marked with [lastsBeyondPage] with `keepalive`, so that closing the page does not cancel them. All
/// others go through [other].
HttpClientAdapter lastingAdapter(HttpClientAdapter other) => _LastingAdapter(other);

class _LastingAdapter implements HttpClientAdapter {
  _LastingAdapter(this._other);

  final HttpClientAdapter _other;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    if (options.extra[lastsBeyondPage] == true) return _fetchLasting(options, cancelFuture);
    if (requestStream != null) return fetchWithBody(_other, options, requestStream, cancelFuture);
    return _other.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => _other.close(force: force);
}

/// The request leaves before the first `await`: a page that closes gives no second moment.
Future<ResponseBody> _fetchLasting(RequestOptions options, Future<void>? cancelled) async {
  final abort = _AbortController();
  if (cancelled != null) unawaited(cancelled.whenComplete(() => abort.abort()));
  final headers = _Headers();
  options.headers.forEach((name, value) => headers.set(name, '$value'));
  final data = options.data;
  try {
    final answer = await _fetch(
      '${options.uri}',
      _Init(
        method: options.method,
        headers: headers,
        body: data is String ? data.toJS : null,
        credentials: 'same-origin',
        keepalive: true,
        signal: abort.signal,
      ),
    ).toDart;
    final body = await answer.arrayBuffer().toDart;
    return ResponseBody.fromBytes(
      body.toDart.asUint8List(),
      answer.status,
      headers: {
        for (final name in ['content-type', 'date'])
          if (answer.headers.get(name) case final value?) name: [value],
      },
    );
  } on Object {
    throw DioException(requestOptions: options, type: DioExceptionType.connectionError);
  }
}

@JS('fetch')
external JSPromise<_Response> _fetch(String url, _Init init);

extension type _Init._(JSObject _) implements JSObject {
  external factory _Init({
    String method,
    _Headers headers,
    JSString? body,
    String credentials,
    bool keepalive,
    JSObject signal,
  });
}

@JS('Headers')
extension type _Headers._(JSObject _) implements JSObject {
  external _Headers();
  external void set(String name, String value);
  external String? get(String name);
}

@JS('AbortController')
extension type _AbortController._(JSObject _) implements JSObject {
  external _AbortController();
  external JSObject get signal;
  external void abort();
}

extension type _Response._(JSObject _) implements JSObject {
  external int get status;
  external _Headers get headers;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}
