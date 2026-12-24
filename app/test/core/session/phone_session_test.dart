import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/household/places.dart';
import 'package:homeganizr/core/household/today.dart';
import 'package:homeganizr/core/server/server_origin.dart';
import 'package:homeganizr/core/server/server_record.dart';
import 'package:homeganizr/core/session/session.dart';

import '../server/fake_vault.dart';
import '../support.dart';

const _me = 'GET /api/v1/me';
const _signIn = 'POST /api/v1/session';
const _signOut = 'DELETE /api/v1/session';
const _cookie = '__Host-homeganizr_session';
const _safe = 'Path=/; HttpOnly; Secure';

ResponseBody _with(ResponseBody answer, List<String> cookies) =>
    answer..headers = {...answer.headers, 'set-cookie': cookies};

/// The session of a phone, whose cookies the app keeps itself.
void main() {
  late FakeVault vault;
  late ServerRecord record;

  void phoneTest(String name, Future<void> Function(Core core) body) => coreTest(
    name,
    body,
    overrides: [zoneOffsetOverride(Duration.zero)],
    record: () => record = ServerRecord(vault = FakeVault())..moveTo(homeOrigin),
  );

  String? sent() => record.carriedTo(Uri.parse('$homeOrigin/api/v1/me')).header;

  Future<void> signIn(Core core) async {
    core.server.handlers[_signIn] = (_) =>
        _with(json(200, member()), ['$_cookie=a1; $_safe', '__Host-homeganizr_devices=x; $_safe']);
    await core.open();
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    core.server.handlers[_me] = (_) => json(200, member());
    core.socket.hello();
    await core.wait();
  }

  Future<void> places(Core core) =>
      core.container.read(apiProvider).places.listPlaces().then<void>((_) {}, onError: (Object _) {});

  phoneTest('a sign-in keeps the session, and a sign-out erases it and leaves the device remembered', (core) async {
    await signIn(core);
    expect(sent(), '$_cookie=a1; __Host-homeganizr_devices=x');
    expect(vault.held?['session'], 'a1');
    core.server.handlers[_signOut] = (_) => _with(noContent(), ['$_cookie=; Max-Age=0; $_safe']);
    await core.done(core.session.signOut());
    expect(core.state, isA<SignedOut>());
    expect(vault.held, {'origin': homeOrigin, 'devices': 'x'});
  });

  phoneTest('a member who is removed loses the session on the device', (core) async {
    await signIn(core);
    core.server.handlers[_me] = (_) => notSignedIn();
    core.socket.say('session.ended');
    await core.wait();
    expect(core.state, isA<SignedOut>());
    expect(vault.held?.keys, ['origin', 'devices']);
  });

  phoneTest('"Sign out everywhere else" goes on with the new session, and a late 401 of the old one ends nothing', (
    core,
  ) async {
    await signIn(core);
    final late = Held();
    core.server.handlers['GET /api/v1/places'] = late.call;
    final early = places(core);
    await core.wait();

    final answer = Held();
    core.server.handlers['POST /others'] = answer.call;
    final others = core.session.signOutOthers(() => core.container.read(dioProvider).post<Object?>('/others'));
    await core.wait();
    core.socket.say('session.ended');
    await core.wait();
    answer.answer(_with(noContent(), ['$_cookie=b2; $_safe']));
    await core.done(others);
    await core.wait();
    expect(core.state, isA<SignedIn>());
    expect(core.sockets, hasLength(2));

    late.answer(_with(notSignedIn(), ['$_cookie=; Max-Age=0; $_safe']));
    await core.done(early);
    await core.wait();
    expect(core.state, isA<SignedIn>());
    expect(sent(), startsWith('$_cookie=b2'));
    expect(vault.held?['session'], 'b2');
  });

  phoneTest('another server starts with nobody and nothing of the one before', (core) async {
    core.server.handlers['GET /api/v1/places'] = (_) => json(200, <Object>[]);
    await signIn(core);
    final shown = core.show(householdPlacesProvider);
    await core.wait();
    expect(shown.read().data, isNotNull);
    final old = core.socket;
    core.server.handlers[_me] = (_) => notSignedIn();
    core.server.sent.clear();
    record.moveTo('https://other.example');
    await core.wait();
    expect(core.container.read(serverOriginProvider), 'https://other.example');
    expect(old.closed, isTrue);
    expect(shown.read().data, isNull);
    expect(core.state, isA<SignedOut>());
    expect(core.server.sent.map((request) => request.uri.origin).toSet(), {'https://other.example'});
    expect(core.server.sent.every((request) => !request.headers.containsKey('cookie')), isTrue);
  });

  coreTest('without an address nothing is asked', (core) async {
    await core.open();
    await core.wait(const Duration(minutes: 1));
    expect(core.server.requests, isEmpty);
    expect(core.state, isA<SessionUnknown>());
  }, origin: null);

  group('back from the background', () {
    void go(Core core, List<AppLifecycleState> states) =>
        states.forEach(core.tester.binding.handleAppLifecycleStateChanged);
    const hide = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
    const show = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

    phoneTest('a new connection opens, and what is on screen is read again', (core) async {
      core.server.handlers['GET /api/v1/places'] = (_) => json(200, <Object>[]);
      await signIn(core);
      core.show(householdPlacesProvider);
      await core.wait();
      final reads = core.server.count('GET /api/v1/places');
      go(core, hide);
      await core.wait();
      expect(core.sockets, hasLength(1));
      go(core, show);
      await core.wait();
      expect(core.sockets, hasLength(2));
      expect(core.sockets.first.closed, isTrue);
      core.socket.hello();
      await core.wait();
      expect(core.server.count('GET /api/v1/places'), greaterThan(reads));
    });

    phoneTest('a pause that is running ends at once', (core) async {
      await signIn(core);
      for (var i = 0; i < 8; i++) {
        core.socket.drop();
        await core.wait(const Duration(seconds: 30));
      }
      core.socket.drop();
      final tries = core.sockets.length;
      go(core, hide);
      go(core, show);
      await core.wait();
      expect(core.sockets, hasLength(tries + 1));
      // The pauses start over too.
      core.socket.drop();
      await core.wait(const Duration(seconds: 1));
      expect(core.sockets, hasLength(tries + 2));
    });

    phoneTest("the household's day turns, though no timer ran meanwhile", (core) async {
      await signIn(core);
      core.show(householdDayProvider);
      final day = core.container.read(householdDayProvider)!;
      go(core, hide);
      core.sleep(const Duration(days: 1));
      expect(core.container.read(householdDayProvider), day);
      go(core, show);
      await core.wait();
      expect(core.container.read(householdDayProvider)!.compareTo(day), greaterThan(0));
    });

    phoneTest('a glance at the control center changes nothing', (core) async {
      await signIn(core);
      go(core, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await core.wait();
      expect(core.sockets, hasLength(1));
    });
  });
}
