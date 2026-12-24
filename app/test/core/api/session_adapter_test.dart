import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart';
import 'package:homeganizr/core/api/server_message.dart';
import 'package:homeganizr/core/api/session_adapter.dart';
import 'package:homeganizr/core/live/live_socket.dart';
import 'package:homeganizr/core/server/server_origin.dart';
import 'package:homeganizr/core/server/server_record.dart';

final _raw = Provider<Ref>((ref) => ref);

/// The app's own client against a real server on this computer, over plain http as in development.
void main() {
  late HttpServer server;
  late FutureOr<void> Function(HttpRequest request) answer;
  late List<HttpRequest> requests;
  late ServerRecord record;
  late ProviderContainer container;
  late String origin;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    requests = [];
    server.listen((request) async {
      requests.add(request);
      await answer(request);
    });
    origin = 'http://127.0.0.1:${server.port}';
    record = ServerRecord()..moveTo(origin);
    container = ProviderContainer.test(overrides: [serverRecordProvider.overrideWithValue(record)]);
    // As after a sign-in.
    record.hear(record.carriedTo(Uri.parse(origin)), ['homeganizr_session=a1; Path=/', 'homeganizr_devices=x; Path=/']);
  });

  void reply(HttpRequest request, int status, Object? body, {List<String> cookies = const []}) {
    for (final cookie in cookies) {
      request.response.headers.add('set-cookie', cookie);
    }
    request.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    unawaited(request.response.close());
  }

  String? sent() => record.carriedTo(Uri.parse(origin)).header;

  test('a request carries the cookies and the name of the app, and nothing that only a browser sends', () async {
    answer = (request) => reply(request, 200, {'open': true});
    await container.read(apiProvider).session.getHouseholdCreation();
    final headers = requests.single.headers;
    expect(headers['cookie'], ['homeganizr_session=a1; homeganizr_devices=x']);
    expect(headers['user-agent'], [matches(RegExp(r'^Homeganizr/dev \((iPhone|iPad|Android)\)$'))]);
    expect(headers['origin'], isNull);
    expect(headers['sec-fetch-site'], isNull);
  });

  test('a request that goes around the interceptors carries the same, and its answer counts the same', () async {
    answer = (request) => reply(request, 200, {}, cookies: ['homeganizr_session=b2; Path=/']);
    await sendAtOnce(container.read(_raw), 'DELETE', '/api/v1/session');
    final headers = requests.single.headers;
    expect(headers['cookie'], ['homeganizr_session=a1; homeganizr_devices=x']);
    expect(headers['user-agent'], [startsWith('Homeganizr/')]);
    expect(headers['origin'], isNull);
    expect(sent(), 'homeganizr_session=b2; homeganizr_devices=x');
  });

  test('neither the answer nor a failure shows a cookie to the app', () async {
    answer = (request) => reply(request, 200, {'open': true}, cookies: ['homeganizr_session=b2; Path=/']);
    final dio = container.read(dioProvider);
    final response = await dio.get<Object?>('/api/v1/household-creation');
    expect(response.headers.map.keys, isNot(contains('set-cookie')));
    expect('${response.requestOptions.headers}', isNot(contains('a1')));

    answer = (request) =>
        reply(request, 401, {'code': 'x', 'message': 'No.'}, cookies: ['homeganizr_session=c3; Path=/']);
    final failure = await dio.get<Object?>('/').then<Object?>((_) => null, onError: (Object error) => error);
    expect((failure! as ServerMessage).requestOptions.headers.keys, isNot(contains('cookie')));
    expect('$failure', isNot(contains('homeganizr_session')));
  });

  test('a redirect is not followed, by any kind of request', () async {
    final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => other.close(force: true));
    final strangers = <HttpRequest>[];
    other.listen((request) {
      strangers.add(request);
      reply(request, 200, {'open': true});
    });
    answer = (request) => request.response.redirect(Uri.parse('http://127.0.0.1:${other.port}/'));

    await expectLater(container.read(apiProvider).session.getHouseholdCreation(), throwsA(isA<UnexpectedAnswer>()));
    await expectLater(sendAtOnce(container.read(_raw), 'GET', '/api/v1/me'), throwsA(isA<UnexpectedAnswer>()));
    await expectLater(fetchBytes(container.read(dioProvider), '/api/v1/pictures/a'), throwsA(isA<UnexpectedAnswer>()));
    final lost = Completer<void>();
    openLiveSocket(origin, cookies: (address) => record.carriedTo(address).header)(
      onFrame: (_) {},
      onLost: lost.complete,
    );
    await lost.future;
    expect(requests, hasLength(4));
    expect(strangers, isEmpty);
  });

  test('a request to another origin carries no cookie, and its answer sets none', () async {
    final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => other.close(force: true));
    final strangers = <HttpRequest>[];
    other.listen((request) {
      strangers.add(request);
      reply(request, 200, {}, cookies: ['homeganizr_session=stranger; Path=/']);
    });
    await container.read(dioProvider).get<Object?>('http://127.0.0.1:${other.port}/api/v1/me');
    expect(strangers.single.headers['cookie'], isNull);
    expect(sent(), startsWith('homeganizr_session=a1'));
  });

  test('the bytes of a picture come with the session', () async {
    answer = (request) {
      request.response.add([1, 2, 3]);
      unawaited(request.response.close());
    };
    expect(await fetchBytes(container.read(dioProvider), '/api/v1/pictures/a?size=small'), [1, 2, 3]);
    expect('${requests.single.uri}', '/api/v1/pictures/a?size=small');
    expect(requests.single.headers['cookie'], isNotNull);
  });

  test('a body arrives whole, with its type', () async {
    late String body;
    answer = (request) async {
      body = await utf8.decodeStream(request);
      reply(request, 401, {'code': 'bad_credentials', 'message': 'No.'});
    };
    await container
        .read(apiProvider)
        .session
        .signIn(
          body: const SignInRequest(email: 'sam@example.test', password: 'é'),
        )
        .then<void>((_) {}, onError: (Object _) {});
    expect(jsonDecode(body), {'email': 'sam@example.test', 'password': 'é'});
    expect(requests.single.headers.contentType?.mimeType, 'application/json');
  });

  group('an answer has a limit', () {
    const short = Duration(milliseconds: 300);

    setUp(() {
      container.read(dioProvider).httpClientAdapter = SessionAdapter(
        IOHttpClientAdapter(),
        record,
        patience: short,
        uploadPatience: short * 6,
        mostBytes: 1000,
      );
    });

    Future<void> gaveUp(Future<Object?> request) => expectLater(
      request.timeout(const Duration(seconds: 5)),
      throwsA(isA<NoAnswer>().having((failure) => failure.isCancelled, 'cancelled', isFalse)),
    );

    test('in time, before it starts and between its parts, by every road', () async {
      for (final sent in ['', 'content-length: 9\r\n\r\n', 'content-length: 9\r\n\r\n{']) {
        answer = (request) async {
          if (sent.isEmpty) return;
          (await request.response.detachSocket(writeHeaders: false)).write('HTTP/1.1 200 OK\r\n$sent');
        };
        await gaveUp(container.read(apiProvider).session.getMe());
        await gaveUp(fetchBytes(container.read(dioProvider), '/api/v1/pictures/a'));
        await gaveUp(sendAtOnce(container.read(_raw), 'GET', '/api/v1/me'));
      }
    });

    test('in size, by every road', () async {
      answer = (request) => reply(request, 200, {'open': true, 'more': 'x' * 1000});
      await gaveUp(container.read(apiProvider).session.getMe());
      await gaveUp(fetchBytes(container.read(dioProvider), '/api/v1/pictures/a'));
      await gaveUp(sendAtOnce(container.read(_raw), 'GET', '/api/v1/me'));
    });

    test('but one that comes slowly arrives whole', () async {
      answer = (request) async {
        request.response
          ..headers.contentType = ContentType.json
          ..bufferOutput = false;
        for (final part in ['{"open"', ':', 'true', '}']) {
          request.response.write(part);
          await request.response.flush();
          await Future<void>.delayed(short * 0.6);
        }
        await request.response.close();
      };
      expect((await container.read(apiProvider).session.getHouseholdCreation()).open, isTrue);
    });

    test('and a picture on a slow line has longer', () async {
      answer = (request) async {
        await request.drain<void>();
        await Future<void>.delayed(short * 2);
        reply(request, 409, {'code': 'x', 'message': 'No.'});
      };
      await expectLater(
        container.read(apiProvider).places.setPlacePicture(placeId: 'p1', body: Uint8List(2000)),
        throwsA(isA<ServerMessage>()),
      );
    });
  });

  test('the limits are generous', () {
    final adapter = SessionAdapter(IOHttpClientAdapter(), record);
    // The server gives a picture 3 minutes and at most 10 MB.
    expect(adapter.uploadPatience, greaterThan(const Duration(minutes: 3)));
    expect(adapter.mostBytes, greaterThan(10 * 1000 * 1000));
  });

  group('the live connection', () {
    LiveSocket open({void Function(Object?)? onFrame, void Function()? onLost}) => openLiveSocket(
      origin,
      cookies: (address) => record.carriedTo(address).header,
    )(onFrame: onFrame ?? (_) {}, onLost: onLost ?? () {});

    test('carries the same two headers, hears the frames, and tells when it is lost', () async {
      final opened = Completer<WebSocket>();
      answer = (request) async {
        opened.complete(
          await WebSocketTransformer.upgrade(request)
            ..add('hello'),
        );
      };
      final heard = Completer<Object?>();
      final lost = Completer<void>();
      open(onFrame: heard.complete, onLost: lost.complete);
      expect(await heard.future, 'hello');
      final headers = requests.single.headers;
      expect('${requests.single.uri}', '/api/v1/live');
      expect(headers['cookie'], ['homeganizr_session=a1; homeganizr_devices=x']);
      expect(headers['user-agent'], [startsWith('Homeganizr/')]);
      expect(headers['origin'], isNull);
      await (await opened.future).close();
      await lost.future;
    });

    test('ends at a message that no Homeganizr sends', () async {
      answer = (request) async => (await WebSocketTransformer.upgrade(request))
        ..add('x' * 900 * 1000)
        ..add('x' * 1100 * 1000);
      final frames = <Object?>[];
      final lost = Completer<void>();
      open(onFrame: frames.add, onLost: lost.complete);
      await lost.future.timeout(const Duration(seconds: 10));
      expect(frames, hasLength(1));
      expect(requests.single.headers['sec-websocket-extensions'], isNull);
    });

    test('can be closed while it is still being made, and then says nothing', () async {
      final slow = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(slow.close);
      final asked = Completer<void>();
      final gone = Completer<void>();
      slow.listen((caller) {
        caller.listen((_) => asked.complete(), onDone: gone.complete, onError: (Object _) {});
      });
      var said = 0;
      final socket = openLiveSocket('http://127.0.0.1:${slow.port}', cookies: (_) => null)(
        onFrame: (_) => said += 1,
        onLost: () => said += 1,
      );
      await asked.future;
      socket.close();
      await gone.future.timeout(const Duration(seconds: 5));
      expect(said, 0);
    });

    test('closed after it was made, the server sees it end', () async {
      final opened = Completer<WebSocket>();
      answer = (request) async => opened.complete(await WebSocketTransformer.upgrade(request));
      var lost = 0;
      final hello = Completer<void>();
      final socket = open(onFrame: (_) => hello.complete(), onLost: () => lost += 1);
      (await opened.future).add('hello');
      await hello.future;
      socket.close();
      await (await opened.future).toList();
      expect(lost, 0);
    });
  });
}
