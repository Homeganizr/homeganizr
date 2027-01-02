import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../device/server_clock.dart';
import '../l10n/language.dart';
import '../server/app_version.dart';
import '../server/server_feature.dart';
import '../server/server_origin.dart';
import '../server/server_record.dart';
import '../session/session_epoch.dart';
import 'gen/homeganizr_api.dart';
import 'lasting.dart';
import 'server_message.dart';
import 'session_adapter.dart';

part 'api.g.dart';

const _sentIn = 'homeganizr.session';

/// The one HTTP client. It logs nothing.
///
/// It notes the session in which each request is sent. When the answer is "not signed in", it tells the session. On a
/// phone it also carries the session ([SessionAdapter]); a browser does that by itself.
///
/// While the app is too old for its server ([TooOld]), it sends nothing: a request ends as a cancelled one at once.
@Riverpod(keepAlive: true)
Dio dio(Ref ref) {
  final dio = Dio(BaseOptions(baseUrl: ref.watch(serverOriginProvider) ?? ''));
  dio.httpClientAdapter = kIsWeb
      ? lastingAdapter(dio.httpClientAdapter)
      : SessionAdapter(dio.httpClientAdapter, ref.watch(serverRecordProvider));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        _sign(ref, options);
        final refusal = _refuseToSend(ref, options);
        refusal == null ? handler.next(options) : handler.reject(refusal);
      },
      onResponse: (response, handler) {
        if (ref.mounted) {
          ref.read(serverClockProvider).hear(response.headers.value('date'));
          _hearVersion(ref, response);
        }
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
  if (ref.read(appVersionProvider) case final version?) options.headers[appVersionHeader] = version;
}

/// Not null when the request may not leave. Nothing does from an app that is too old: the server would refuse it. To a
/// server that is too old, only the question about its health does, which tells when it has been upgraded.
RequestFailure? _refuseToSend(Ref ref, RequestOptions options) {
  final blocked =
      ref.read(tooOldProvider) != null || (options.path != _healthPath && ref.read(serverTooOldProvider) != null);
  return blocked ? NoAnswer(options, DioExceptionType.cancel) : null;
}

const _healthPath = '/api/v1/health';

/// Reads the server's version in the raw answer about its health: the oldest servers answer without a field that the
/// contract now requires, so their answer is no `Health`.
void _hearVersion(Ref ref, Response<Object?> response) {
  if (response.requestOptions.path != _healthPath) return;
  if (response.data case {'version': final String version}) {
    ref.read(serverTooOldProvider.notifier).answered(response.requestOptions.baseUrl, version);
  }
}

Future<RequestFailure> _failed(Ref ref, DioException error) async {
  final failure = await requestFailure(error);
  if (!ref.mounted) return failure;
  ref.read(serverClockProvider).hear(error.response?.headers.value('date'));
  if (failure is TooOldAnswer) ref.read(tooOldProvider.notifier).found(error.requestOptions.baseUrl, failure.needed);
  if (failure case ServerMessage(status: 401, code: 'not_signed_in')) {
    final extra = error.requestOptions.extra;
    if (extra[_sentIn] case final int sentIn) {
      final replaced = switch (extra[carriedMark]) {
        final Carried carried => ref.read(serverRecordProvider).hasReplaced(carried),
        _ => false,
      };
      ref.read(sessionEpochProvider).onNotSignedIn?.call(sentIn, replaced: replaced);
    }
  }
  return failure;
}

/// The bytes at [path] of the server, such as a picture, read with the session. It throws a [RequestFailure].
Future<Uint8List> fetchBytes(Dio dio, String path, {CancelToken? cancelToken}) async {
  final answer = await dio.get<Uint8List>(
    path,
    options: Options(responseType: ResponseType.bytes),
    cancelToken: cancelToken,
  );
  return answer.data!;
}

/// The text of an answer. A cancel also ends the wait for a body that is slow or never ends, and closes it.
Future<String> _text(Stream<List<int>> body, CancelToken? cancelToken) async {
  final text = StringBuffer();
  final done = Completer<void>();
  final parts = body
      .cast<List<int>>()
      .transform(utf8.decoder)
      .listen(text.write, onError: done.completeError, onDone: done.complete, cancelOnError: true);
  try {
    await Future.any([done.future, if (cancelToken != null) cancelToken.whenCancel.then<void>((error) => throw error)]);
  } finally {
    // Not awaited: a server that hangs could hold it up.
    unawaited(parts.cancel());
  }
  return text.toString();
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
  if (_refuseToSend(ref, options) case final refusal?) throw refusal;
  final data = options.data;
  final sent = data is String ? Stream.value(utf8.encode(data)) : null;
  try {
    final answer = await Future.any([
      dio.httpClientAdapter.fetch(options, sent, cancelToken?.whenCancel),
      if (cancelToken != null) cancelToken.whenCancel.then<ResponseBody>((error) => throw error),
    ]);
    final text = await _text(answer.stream, cancelToken);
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
