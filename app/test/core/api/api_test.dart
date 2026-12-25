import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/api/server_message.dart';
import 'package:homeganizr/core/l10n/language.dart';

class _Server implements HttpClientAdapter {
  _Server(this.answer);

  final ResponseBody Function(RequestOptions) answer;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancelled) async {
    requests.add(options);
    return answer(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object? body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    'content-type': ['application/json'],
  },
);

void main() {
  (ProviderContainer, _Server) serve(ResponseBody Function(RequestOptions) answer) {
    final server = _Server(answer);
    final container = ProviderContainer.test();
    container.read(dioProvider).httpClientAdapter = server;
    return (container, server);
  }

  Future<Object?> failureOf(ProviderContainer container, Future<Object?> Function(HomeganizrApi) send) async {
    try {
      await send(container.read(apiProvider));
    } on Object catch (error) {
      return error;
    }
    return null;
  }

  test('each request names the language of that moment', () async {
    final (container, server) = serve(
      (_) => _json(200, {'status': 'ok', 'version': '1.0.0', 'minimum_app_version': '0.0.1'}),
    );
    for (final code in ['fr', 'es', 'xx']) {
      container.read(currentLanguageProvider.notifier).choose(code);
      await container.read(apiProvider).system.getHealth();
    }
    expect(server.requests.map((r) => r.headers['Accept-Language']), ['fr', 'es', 'es']);
  });

  test("a refusal is the server's own words, with its status and code", () async {
    final (container, _) = serve((_) => _json(422, {'code': 'invalid_schedule', 'message': 'Non.', 'field': 'end'}));
    final error = await failureOf(container, (api) => api.session.getMe());
    expect(
      error,
      isA<ServerMessage>()
          .having((e) => e.text, 'text', 'Non.')
          .having((e) => e.status, 'status', 422)
          .having((e) => e.code, 'code', 'invalid_schedule')
          .having((e) => e.field, 'field', 'end')
          .having((e) => e.isExpectedRefusal, 'isExpectedRefusal', isTrue),
    );
  });

  test('a refused picture is read too, though a picture is bytes', () async {
    final (container, _) = serve((_) => _json(404, {'code': 'picture_not_found', 'message': 'Gone.'}));
    final error = await failureOf(container, (api) => api.pictures.getPicture(pictureId: 'x'));
    expect(error, isA<ServerMessage>().having((e) => e.code, 'code', 'picture_not_found'));
  });

  test('an answer without the error shape keeps its status', () async {
    final (container, _) = serve((_) => ResponseBody.fromString('<html>too large</html>', 413));
    final error = await failureOf(container, (api) => api.session.getMe());
    expect(error, isA<UnexpectedAnswer>().having((e) => e.status, 'status', 413));
  });

  test('a lost connection is no answer', () async {
    final (container, _) = serve(
      (options) => throw DioException(requestOptions: options, type: DioExceptionType.connectionError),
    );
    expect(await failureOf(container, (api) => api.session.getMe()), isA<NoAnswer>());
  });

  test('a failure holds neither the request nor the answer', () async {
    final (container, _) = serve((_) => _json(401, {'code': 'bad_credentials', 'message': 'Wrong secret-answer.'}));
    final error = await failureOf(
      container,
      (api) => api.session.signIn(
        body: const SignInRequest(email: 'ada@example.test', password: 'secret-password'),
      ),
    );
    final failure = error! as ServerMessage;
    expect(failure.requestOptions.data, isNull);
    expect(failure.response, isNull);
    expect('$failure', allOf(isNot(contains('secret')), isNot(contains('ada@'))));
  });

  test('a path parameter cannot lead to another address', () async {
    final (container, server) = serve((_) => _json(200, null));
    await failureOf(container, (api) => api.places.deletePlace(placeId: 'a/../b?c#d'));
    expect(server.requests.single.uri.path, '/api/v1/places/a%2F..%2Fb%3Fc%23d');
    expect(await failureOf(container, (api) => api.places.deletePlace(placeId: '..')), isNotNull);
    expect(server.requests, hasLength(1));
  });

  test('the text of a request does not hold its secrets', () {
    final requests = [
      const SignInRequest(email: 'sam@example.test', password: 'secret'),
      const PasswordResetCompletion(token: 'secret', password: 'secret'),
      const AcceptInviteRequest(token: 'secret', password: 'secret'),
      const SetupRequest(
        code: 'secret',
        name: 'Sam',
        email: 'sam@example.test',
        password: 'secret',
        timeZone: 'Europe/Paris',
        language: Language.en,
      ),
    ];
    expect(requests.join(), isNot(contains('secret')));
  });
}
