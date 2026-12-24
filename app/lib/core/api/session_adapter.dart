import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../server/app_name.dart';
import '../server/server_record.dart';

/// The mark, in the `extra` of a request, of what it carried: a [Carried].
const carriedMark = 'homeganizr.carried';

/// Does for a phone what a browser does by itself: it adds the cookies of the server, and takes the new ones.
///
/// It is an adapter and not an interceptor, so that no request goes around it. The cookies never leave it: neither the
/// request nor the answer that the app sees has one. No `Origin` is sent. Only a browser has one, and the server lets a
/// request without it pass.
///
/// It also holds the limits that a browser has of its own, for the time and the size of an answer. They are here and not
/// in the options of dio, because `sendAtOnce` goes around dio.
class SessionAdapter implements HttpClientAdapter {
  SessionAdapter(
    this._other,
    this._record, {
    this.patience = const Duration(seconds: 60),
    this.uploadPatience = const Duration(seconds: 200),
    this.mostBytes = 20 * 1000 * 1000,
  });

  final HttpClientAdapter _other;
  final ServerRecord _record;

  /// How long an answer may take to start, and then to bring its next part.
  final Duration patience;

  /// How long a picture may take on its way, and then its answer to start. The server gives it 3 minutes, and says so
  /// itself when they are over.
  final Duration uploadPatience;

  /// The most that an answer may hold, unpacked. The server keeps pictures far smaller than the 10 MB it takes.
  final int mostBytes;

  static const _own = {'cookie', 'origin', 'user-agent'};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final carried = _record.carriedTo(options.uri);
    options.extra[carriedMark] = carried;
    final headers = {
      for (final MapEntry(:key, :value) in options.headers.entries)
        if (!_own.contains(key.toLowerCase())) key: value,
      'user-agent': appName(),
      'cookie': ?carried.header,
    };
    final wait = options.data is List<int> ? uploadPatience : patience;
    final ResponseBody answer;
    try {
      answer = await _other.fetch(
        // A redirect could lead to another host.
        options.copyWith(
          headers: headers,
          followRedirects: false,
          connectTimeout: const Duration(seconds: 15),
          sendTimeout: wait,
          receiveTimeout: wait,
        ),
        requestStream,
        cancelFuture,
      );
    } on DioException catch (error) {
      throw error.copyWith(requestOptions: options);
    }
    final setCookies = answer.headers['set-cookie'] ?? const [];
    answer.headers = {...answer.headers}..remove('set-cookie');
    _record.hear(carried, setCookies);
    answer.stream = _limited(answer.stream, options);
    return answer;
  }

  /// [body], until it stalls or grows too large. Its connection is closed then.
  Stream<Uint8List> _limited(Stream<Uint8List> body, RequestOptions options) {
    final out = StreamController<Uint8List>();
    late final StreamSubscription<Uint8List> parts;
    Timer? stalled;
    var length = 0;
    // Nothing waits for the end of `parts`: a server that hangs could hold it up.
    void end([Object? error]) {
      stalled?.cancel();
      unawaited(parts.cancel());
      if (out.isClosed) return;
      if (error != null) out.addError(error);
      unawaited(out.close());
    }

    void wait() {
      stalled?.cancel();
      if (out.isClosed) return;
      stalled = Timer(patience, () => end(DioException.receiveTimeout(timeout: patience, requestOptions: options)));
    }

    out
      ..onListen = () {
        wait();
        parts = body.listen(
          (part) {
            wait();
            length += part.length;
            length > mostBytes ? end(DioException(requestOptions: options, message: 'too large')) : out.add(part);
          },
          onError: (Object error) => end(error),
          onDone: end,
        );
      }
      ..onPause = () {
        stalled?.cancel();
        parts.pause();
      }
      ..onResume = () {
        wait();
        parts.resume();
      }
      ..onCancel = end;
    return out.stream;
  }

  @override
  void close({bool force = false}) => _other.close(force: force);
}
