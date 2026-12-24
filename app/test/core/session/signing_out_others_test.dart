import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/device/tabs.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/core/session/signing_out_others.dart';

import '../support.dart';

const _me = 'GET /api/v1/me';

/// The other tabs of the browser.
class _Tabs implements TabLine {
  void Function(Object? message)? _listen;
  final posted = <Map<String, Object?>>[];

  TabLine open(void Function(Object? message) listen) {
    _listen = listen;
    return this;
  }

  void say(Object? message) => _listen?.call(message);

  @override
  void post(Map<String, Object?> message) => posted.add(message);

  @override
  void close() => _listen = null;
}

void main() {
  const second = Duration(seconds: 1);
  const started = {'kind': 'started', 'id': 'a'};
  const settled = {'kind': 'settled', 'id': 'a'};
  late _Tabs tabs;

  void tabTest(String name, Future<void> Function(Core core) body) {
    final line = _Tabs();
    coreTest(name, (core) async {
      tabs = line;
      await core.open(me: member());
      core.socket.hello();
      await core.wait();
      core.server.requests.clear();
      await body(core);
    }, overrides: [tabLineProvider.overrideWithValue(line.open)]);
  }

  Future<void> places(Core core) =>
      core.container.read(apiProvider).places.listPlaces().then<void>((_) {}, onError: (Object _) {});

  tabTest('the other tabs hear the start and the end of the request, and nothing about who is signed in', (core) async {
    final answer = Completer<String>();
    final sent = core.session.signOutOthers(() => answer.future);
    expect(tabs.posted.map((one) => one['kind']), ['started']);
    answer.complete('done');
    expect(await core.done(sent), 'done');
    expect(tabs.posted.map((one) => one['kind']), ['started', 'settled']);
    expect(tabs.posted.first['id'], tabs.posted.last['id']);
    expect(tabs.posted.expand((one) => one.keys).toSet(), {'kind', 'id'});
  });

  tabTest('a request that fails is over too', (core) async {
    expect(await core.failureOf(core.session.signOutOthers<void>(() async => throw StateError(''))), isA<StateError>());
    expect(tabs.posted.last['kind'], 'settled');
  });

  tabTest('session.ended here waits for the answer, then asks once, and the window connects again', (core) async {
    final answer = Completer<void>();
    final sent = core.session.signOutOthers(() => answer.future);
    core.socket
      ..say('session.ended')
      ..say('session.ended');
    await core.wait(second);
    expect(core.server.count(_me), 0);
    answer.complete();
    await core.done(sent);
    await core.wait();
    expect(core.server.count(_me), 1);
    expect(core.state, isA<SignedIn>());
    expect(core.sockets, hasLength(2));
  });

  tabTest('session.ended waits for another tab, and what the server says decides', (core) async {
    tabs.say(started);
    core.server.handlers[_me] = (_) => notSignedIn();
    core.socket.say('session.ended');
    await core.wait(second);
    expect(core.server.count(_me), 0);
    expect(core.state, isA<SignedIn>());
    tabs.say(settled);
    await core.wait();
    expect(core.server.count(_me), 1);
    expect(core.state, isA<SignedOut>());
  });

  tabTest('a tab that says nothing more is waited for 10 seconds', (core) async {
    tabs.say(started);
    core.socket.say('session.ended');
    await core.wait(const Duration(milliseconds: 9900));
    expect(core.server.count(_me), 0);
    await core.wait(const Duration(milliseconds: 100));
    expect(core.server.count(_me), 1);
  });

  tabTest('a 401 meanwhile asks after the wait, and the session goes on', (core) async {
    tabs.say(started);
    core.server.handlers['GET /api/v1/places'] = (_) => notSignedIn();
    await core.done(places(core));
    expect(core.state, isA<SignedIn>());
    expect(core.server.count(_me), 0);
    tabs.say(settled);
    await core.wait();
    expect(core.server.count(_me), 1);
    expect(core.state, isA<SignedIn>());
  });

  tabTest('without anything on its way, a 401 ends the session at once', (core) async {
    tabs
      ..say(started)
      ..say(settled);
    core.server.handlers['GET /api/v1/places'] = (_) => notSignedIn();
    await core.done(places(core));
    expect(core.state, isA<SignedOut>());
    expect(core.server.count(_me), 0);
  });

  tabTest('a message alone does nothing, and one that is not ours does not delay', (core) async {
    for (final message in <Object?>[
      null,
      'started',
      {'kind': 'ended', 'id': 'a'},
      {'kind': 'started', 'id': ''},
      {'kind': 'started', 'id': 'x' * 65},
      {'kind': 'started', 'id': 1},
    ]) {
      tabs.say(message);
    }
    expect(core.state, isA<SignedIn>());
    core.socket.say('session.ended');
    await core.wait();
    expect(core.server.count(_me), 1);
  });

  group('a sign-out', () {
    const signOut = 'DELETE /api/v1/session';

    tabTest('waits for the answer to another tab, whose new cookie would sign the browser in again', (core) async {
      tabs.say(started);
      core.server.handlers[signOut] = (_) => noContent();
      final both = [core.session.signOut(), core.session.signOut()];
      await core.wait(second);
      expect(core.server.count(signOut), 0);
      expect(core.state, isA<SignedIn>());
      tabs.say(settled);
      await core.done(Future.wait(both));
      expect(core.server.count(signOut), 1);
      expect(core.state, isA<SignedOut>().having((s) => s.onPurpose, 'onPurpose', isTrue));
    });

    tabTest('waits for the answer to this window', (core) async {
      final answer = Completer<void>();
      final sent = core.session.signOutOthers(() => answer.future);
      core.server.handlers[signOut] = (_) => noContent();
      final leaving = core.session.signOut();
      await core.wait(second);
      expect(core.server.count(signOut), 0);
      answer.complete();
      await core.done(sent);
      await core.done(leaving);
      expect(core.server.count(signOut), 1);
      expect(core.state, isA<SignedOut>());
    });

    tabTest('goes after 10 seconds behind a tab that says nothing more', (core) async {
      tabs.say(started);
      core.server.handlers[signOut] = (_) => noContent();
      final leaving = core.session.signOut();
      await core.wait(const Duration(milliseconds: 9900));
      expect(core.server.count(signOut), 0);
      await core.wait(const Duration(milliseconds: 100));
      await core.done(leaving);
      expect(core.server.count(signOut), 1);
      expect(core.state, isA<SignedOut>());
    });

    tabTest('goes at once, and once, when the window closes meanwhile', (core) async {
      tabs.say(started);
      core.server.handlers[signOut] = (_) => noContent();
      final leaving = core.session.signOut();
      await core.wait(second);
      final binding = core.tester.binding;
      binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      addTearDown(
        () => binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      // No pump and no await between: a page that closes runs no timer any more.
      expect(core.server.count(signOut), 1);
      await core.done(leaving);
      tabs.say(settled);
      await core.wait();
      expect(core.server.count(signOut), 1);
      expect(core.state, isA<SignedOut>());
    });
  });

  final early = _Tabs();
  coreTest('the first question gets a 401 while a tab is at it: the app asks again after the wait', (core) async {
    final held = Held();
    core.server.handlers[_me] = held.call;
    await core.open();
    early.say(started);
    held.answer(notSignedIn());
    await core.wait();
    expect(core.state, isA<SessionUnknown>().having((s) => s.failed, 'failed', isFalse));
    early.say(settled);
    await core.wait();
    held.answer(json(200, member()));
    await core.wait();
    expect(core.state, isA<SignedIn>());
  }, overrides: [tabLineProvider.overrideWithValue(early.open)]);

  testWidgets('however many tabs speak, the number that is remembered is bounded', (tester) async {
    final line = _Tabs();
    final others = SigningOutOthers(line.open);
    for (var i = 0; i < 40; i++) {
      line.say({'kind': 'started', 'id': '$i'});
    }
    for (var i = 0; i < 32; i++) {
      line.say({'kind': 'settled', 'id': '$i'});
    }
    expect(others.onItsWay, isFalse);
    others.close();
  });
}
