import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../device/server_clock.dart';
import '../l10n/language.dart';
import '../session/session_epoch.dart';
import 'gen/homeganizr_api.dart';
import 'lasting.dart';
import 'server_message.dart';

part 'api.g.dart';

/// Where the server is. On web it is always the page's own origin: the session cookie belongs to it, and the browser
/// sends the cookie by itself. A phone has no origin; its build names the server.
final String apiOrigin = kIsWeb ? Uri.base.origin : const String.fromEnvironment('API_ORIGIN');

const _sentIn = 'homeganizr.session';

/// The one HTTP client. It logs nothing.
///
/// It notes the session in which each request is sent. When the answer is "not signed in", it tells the session.
@Riverpod(keepAlive: true)
Dio dio(Ref ref) {
  final dio = Dio(BaseOptions(baseUrl: apiOrigin));
  dio.httpClientAdapter = lastingAdapter(dio.httpClientAdapter);
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        _sign(ref, options);
        handler.next(options);
      },
      onResponse: (response, handler) {
        ref.read(serverClockProvider).hear(response.headers.value('date'));
        handler.next(response);
      },
      onError: (error, handler) async => handler.next(await _failed(ref, error)),
    ),
  );
  ref.onDispose(dio.close);
  return dio;
}

/// The client made from api/openapi.yaml. A call throws a [RequestFailure].
@Riverpod(keepAlive: true)
HomeganizrApi api(Ref ref) => HomeganizrApi(ref.watch(dioProvider));

void _sign(Ref ref, RequestOptions options) {
  // Read at each request, so that text made by the server comes back in the current language.
  options.headers['Accept-Language'] = ref.read(currentLanguageProvider).languageCode;
  options.extra[_sentIn] = ref.read(sessionEpochProvider).number;
}

Future<RequestFailure> _failed(Ref ref, DioException error) async {
  final failure = await requestFailure(error);
  if (!ref.mounted) return failure;
  ref.read(serverClockProvider).hear(error.response?.headers.value('date'));
  if (failure case ServerMessage(status: 401, code: 'not_signed_in')) {
    if (error.requestOptions.extra[_sentIn] case final int sentIn) {
      ref.read(sessionEpochProvider).onNotSignedIn?.call(sentIn);
    }
  }
  return failure;
}

/// A request that must reach the server also when the page closes: a sign-out, a count. It leaves in the moment of this
/// call. The generated client cannot do that: dio starts a request in a timer, and a closing page runs none.
///
/// [path] has its parameters encoded already. It answers the decoded JSON, or null for an answer without a body, and
/// throws a [RequestFailure].
Future<Object?> sendAtOnce(Ref ref, String method, String path, {Object? body, CancelToken? cancelToken}) async {
  final dio = ref.read(dioProvider);
  final options = Options(
    method: method,
    contentType: body == null ? null : Headers.jsonContentType,
    headers: {'Accept': 'application/json'},
    extra: {lastsBeyondPage: true},
  ).compose(dio.options, path, data: body == null ? null : jsonEncode(body));
  _sign(ref, options);
  final data = options.data;
  final sent = data is String ? Stream.value(utf8.encode(data)) : null;
  try {
    final answer = await Future.any([
      dio.httpClientAdapter.fetch(options, sent, cancelToken?.whenCancel),
      if (cancelToken != null) cancelToken.whenCancel.then<ResponseBody>((error) => throw error),
    ]);
    final text = await utf8.decodeStream(answer.stream);
    final ok = answer.statusCode >= 200 && answer.statusCode < 300;
    final response = Response<Object?>(
      requestOptions: options,
      statusCode: answer.statusCode,
      headers: Headers.fromMap(answer.headers),
      data: ok && text.isNotEmpty ? jsonDecode(text) : text,
    );
    if (!ok) {
      throw DioException.badResponse(statusCode: answer.statusCode, requestOptions: options, response: response);
    }
    if (ref.mounted) ref.read(serverClockProvider).hear(response.headers.value('date'));
    return text.isEmpty ? null : response.data;
  } on DioException catch (error) {
    throw await _failed(ref, error);
  } on Exception {
    // An answer that is no JSON, or that broke off.
    throw await _failed(ref, DioException(requestOptions: options));
  }
}
