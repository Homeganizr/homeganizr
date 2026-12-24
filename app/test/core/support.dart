import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/api/session_adapter.dart';
import 'package:homeganizr/core/device/device.dart';
import 'package:homeganizr/core/live/live.dart';
import 'package:homeganizr/core/live/live_socket.dart';
import 'package:homeganizr/core/server/server_origin.dart';
import 'package:homeganizr/core/server/server_record.dart';
import 'package:homeganizr/core/session/session.dart';

/// The answer to a request, now or later.
typedef Handler = FutureOr<ResponseBody> Function(RequestOptions request);

/// Stands in for the server. A request without a handler fails like a lost connection.
class FakeServer implements HttpClientAdapter {
  final handlers = <String, Handler>{
    // It has its household, like every server after its first run.
    'GET /api/v1/setup': (_) => refusal(404, 'not_found'),
  };

  /// What was asked, such as "GET /api/v1/me".
  final requests = <String>[];
  final sent = <RequestOptions>[];

  int count(String request) => requests.where((r) => r == request).length;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? body, Future<void>? cancelled) async {
    final request = '${options.method} ${options.path}';
    requests.add(request);
    sent.add(options);
    final handler = handlers[request];
    if (handler == null) throw DioException(requestOptions: options, type: DioExceptionType.connectionError);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

/// A handler that waits until the test answers, one [answer] for each request in their order.
class Held {
  final _waiting = <Completer<ResponseBody>>[];
  int _answered = 0;

  int get waiting => _waiting.length - _answered;

  Future<ResponseBody> call(RequestOptions _) {
    final answer = Completer<ResponseBody>();
    _waiting.add(answer);
    return answer.future;
  }

  void answer(ResponseBody body) => _waiting[_answered++].complete(body);

  /// Answers a later request before the earlier ones.
  void answerAt(int index, ResponseBody body) => _waiting[index].complete(body);
}

ResponseBody json(int status, Object? body, {String? date}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    'content-type': ['application/json'],
    if (date != null) 'date': [date],
  },
);

ResponseBody noContent() => ResponseBody.fromString('', 204);
ResponseBody notSignedIn() => json(401, {'code': 'not_signed_in', 'message': 'Sign in.'});
ResponseBody refusal(int status, String code) => json(status, {'code': code, 'message': 'Server words.'});

Map<String, Object?> member({
  String id = 'sam',
  int version = 1,
  String language = 'en',
  String timeFormat = 'h12',
  String timeZone = 'Test/Zone',
}) => {
  'version': version,
  'member': {
    'id': id,
    'name': id,
    'email': '$id@example.test',
    'colour': 'cyan',
    'language': language,
    'time_format': timeFormat,
    'owner': true,
  },
  'household': {'time_zone': timeZone},
};

class FakeSocket implements LiveSocket {
  FakeSocket(this._onFrame, this._onLost);
  final void Function(Object? frame) _onFrame;
  final void Function() _onLost;
  bool closed = false;

  void say(String type, [Map<String, Object?> more = const {}]) => frame(jsonEncode({'type': type, ...more}));
  void hello([String version = 'dev']) => say('hello', {'version': version});
  void frame(Object? frame) => _onFrame(frame);

  /// The connection drops, or the server refuses it.
  void drop() => _onLost();

  @override
  void close() => closed = true;
}

class FakeStorage implements DeviceStorage {
  FakeStorage([Map<String, String>? values]) : values = {...?values};
  final Map<String, String> values;

  @override
  String? read(String key) => values[key];
  @override
  void write(String key, String value) => values[key] = value;
  @override
  void remove(String key) => values.remove(key);

  final _watchers = <(String, void Function(String?))>[];

  @override
  void Function() watch(String key, void Function(String? value) changed) {
    final watcher = (key, changed);
    _watchers.add(watcher);
    return () => _watchers.remove(watcher);
  }

  /// Another tab stores [value].
  void writeFromTab(String key, String value) {
    values[key] = value;
    for (final (watched, changed) in _watchers.toList()) {
      if (watched == key) changed(value);
    }
  }
}

class _TestTime implements DeviceTime {
  _TestTime(this._tester) : _start = _tester.binding.clock.now();
  final WidgetTester _tester;
  final DateTime _start;

  /// How wrong the device's clock is.
  Duration error = Duration.zero;

  @override
  DateTime now() => _tester.binding.clock.now().add(error);
  @override
  Duration elapsed() => _tester.binding.clock.now().difference(_start);
  @override
  void away() {}
  @override
  void back() {}
}

/// The server of every test that names no other.
const homeOrigin = 'https://home.example.test';

/// The parts of core/ with a server, a socket and a clock that the test holds.
class Core {
  /// With a [record], the app is a phone that keeps its cookies there, and the address comes from it too.
  Core(
    this.tester, {
    Map<String, String>? stored,
    List<Override> overrides = const [],
    String? origin = homeOrigin,
    ServerRecord? record,
  }) : time = _TestTime(tester),
       storage = FakeStorage(stored) {
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        deviceTimeProvider.overrideWithValue(time),
        deviceStorageProvider.overrideWithValue(storage),
        if (record != null)
          serverRecordProvider.overrideWithValue(record)
        else if (origin != null)
          serverOriginProvider.overrideWithValue(origin),
        liveSocketProvider.overrideWithValue(({required onFrame, required onLost}) {
          final socket = FakeSocket(onFrame, onLost);
          sockets.add(socket);
          return socket;
        }),
        ...overrides,
      ],
    );
    // Another address makes another client, for the same server.
    container.listen(
      dioProvider,
      (_, dio) => dio.httpClientAdapter = record == null ? server : SessionAdapter(server, record),
      fireImmediately: true,
    );
  }

  final WidgetTester tester;
  final DeviceTime time;

  /// The phone sleeps: the time goes on, and no timer runs.
  void sleep(Duration duration) => (time as _TestTime).error += duration;
  final FakeStorage storage;
  final server = FakeServer();
  final sockets = <FakeSocket>[];
  late final ProviderContainer container;

  Session get session => container.read(sessionProvider.notifier);
  SessionState get state => container.read(sessionProvider);
  FakeSocket get socket => sockets.last;

  /// Lets every answer that is ready arrive, or moves the time.
  Future<void> wait([Duration duration = Duration.zero]) async {
    await tester.pump(duration);
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
  }

  /// The outcome of [work]. The time in a test stands still, so an `await` alone would never end.
  Future<T> done<T>(Future<T> work) async {
    var ended = false;
    void end() => ended = true;
    unawaited(work.then((_) => end(), onError: (Object _) => end()));
    for (var i = 0; i < 20 && !ended; i++) {
      await wait();
    }
    if (!ended) throw StateError('still waiting');
    return work;
  }

  /// Why [work] failed, or null when it did not.
  Future<Object?> failureOf(Future<Object?> work) =>
      done(work.then<Object?>((_) => null, onError: (Object error) => error));

  /// Starts the session and the live connection with [me] signed in, or with nobody.
  Future<void> open({Map<String, Object?>? me}) async {
    server.handlers['GET /api/v1/me'] ??= (_) => me == null ? notSignedIn() : json(200, me);
    container.listen(liveUpdatesProvider, (_, _) {});
    await wait();
  }

  /// A screen that shows [provider], until the function that it returns is called.
  ProviderSubscription<T> show<T>(ProviderListenable<T> provider) => container.listen(provider, (_, _) {});
}

/// A household that is always [ahead] of UTC.
Override zoneOffsetOverride(Duration ahead) => zoneOffsetProvider.overrideWithValue((_, _) => ahead);

/// A test with fake time. [Core.wait] moves it.
void coreTest(
  String name,
  Future<void> Function(Core core) body, {
  Map<String, String>? stored,
  List<Override> overrides = const [],
  String? origin = homeOrigin,
  ServerRecord Function()? record,
}) {
  testWidgets(name, (tester) async {
    final core = Core(tester, stored: stored, overrides: overrides, origin: origin, record: record?.call());
    try {
      await body(core);
    } finally {
      core.container.dispose();
    }
  });
}
