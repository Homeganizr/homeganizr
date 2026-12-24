import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/lasting.dart';

/// As dio's adapter for the browser: it listens to its own answer only after it has read the body.
class _Browser implements HttpClientAdapter {
  int sent = 0;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancelled) async {
    final answer = Completer<ResponseBody>();
    unawaited(
      cancelled?.then((_) {
        answer.completeError(DioException.requestCancelled(requestOptions: options, reason: 'aborted'));
      }),
    );
    await body?.toList();
    sent += 1;
    return answer.future;
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final cancelled = isA<DioException>().having((error) => error.type, 'type', DioExceptionType.cancel);
  Stream<Uint8List> body() => Stream.fromIterable([for (var i = 0; i < 200; i++) utf8.encode('text')]);

  // An error that nobody listens to fails a test.
  test('a request that is given up while its body is read fails, and nothing else does', () async {
    final browser = _Browser();
    final token = CancelToken();
    final answer = fetchWithBody(browser, RequestOptions(cancelToken: token), body(), token.whenCancel);
    token.cancel();
    await expectLater(answer, throwsA(cancelled));
    await pumpEventQueue();
  });

  test('a request that is given up already is not sent', () async {
    final browser = _Browser();
    final token = CancelToken()..cancel();
    await expectLater(
      fetchWithBody(browser, RequestOptions(cancelToken: token), body(), token.whenCancel),
      throwsA(cancelled),
    );
    await pumpEventQueue();
    expect(browser.sent, 0);
  });
}
