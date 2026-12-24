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
class SessionAdapter implements HttpClientAdapter {
  SessionAdapter(this._other, this._record);

  final HttpClientAdapter _other;
  final ServerRecord _record;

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
    final ResponseBody answer;
    try {
      answer = await _other.fetch(
        // A redirect could lead to another host.
        options.copyWith(
          headers: headers,
          followRedirects: false,
          // A browser has limits of its own.
          connectTimeout: options.connectTimeout ?? const Duration(seconds: 15),
          receiveTimeout: options.receiveTimeout ?? const Duration(seconds: 60),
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
    return answer;
  }

  @override
  void close({bool force = false}) => _other.close(force: force);
}
