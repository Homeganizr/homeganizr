import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../device/server_clock.dart';
import '../l10n/language.dart';
import '../session/session_epoch.dart';
import 'gen/homeganizr_api.dart';
import 'keepalive.dart';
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
  dio.httpClientAdapter = withKeepalive(dio.httpClientAdapter);
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        // Read at each request, so that text made by the server comes back in the current language.
        options.headers['Accept-Language'] = ref.read(currentLanguageProvider).languageCode;
        options.extra[_sentIn] = ref.read(sessionEpochProvider).number;
        handler.next(options);
      },
      onResponse: (response, handler) {
        ref.read(serverClockProvider).hear(response.headers.value('date'));
        handler.next(response);
      },
      onError: (error, handler) async {
        ref.read(serverClockProvider).hear(error.response?.headers.value('date'));
        final failure = await requestFailure(error);
        if (failure case ServerMessage(status: 401, code: 'not_signed_in')) {
          if (error.requestOptions.extra[_sentIn] case final int sentIn) {
            ref.read(sessionEpochProvider).onNotSignedIn?.call(sentIn);
          }
        }
        handler.next(failure);
      },
    ),
  );
  ref.onDispose(dio.close);
  return dio;
}

/// The client made from api/openapi.yaml. A call throws a [RequestFailure].
@Riverpod(keepAlive: true)
HomeganizrApi api(Ref ref) => HomeganizrApi(ref.watch(dioProvider));
