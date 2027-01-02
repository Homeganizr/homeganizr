import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/household/places.dart';
import 'package:homeganizr/core/live/live_connection.dart';
import 'package:homeganizr/core/live/live_socket.dart';
import 'package:homeganizr/core/session/session.dart';

import '../support.dart';

const _me = 'GET /api/v1/me';
const _places = 'GET /api/v1/places';

void main() {
  const hour = Duration(hours: 1);
  const second = Duration(seconds: 1);

  test('the address is on the same server, with wss for https', () {
    expect('${liveAddress('https://house.example')}', 'wss://house.example/api/v1/live');
    expect('${liveAddress('http://localhost:5180')}', 'ws://localhost:5180/api/v1/live');
    expect(
      '${liveAddress('https://house.example', version: '1.2.3')}',
      'wss://house.example/api/v1/live?app_version=1.2.3',
    );
  });

  test('the pause grows, is drawn between half and all of its step, and is capped', () {
    int pause(int failures, double random) => LiveConnection.pauseAfter(failures, () => random).inMilliseconds;
    expect([for (var i = 0; i < 7; i++) pause(i, 1)], [1000, 2000, 4000, 8000, 16000, 30000, 30000]);
    expect([for (var i = 0; i < 7; i++) pause(i, 0)], [500, 1000, 2000, 4000, 8000, 15000, 15000]);
    expect(pause(5000, 1), 30000);
  });

  coreTest('there is one connection, and only while somebody is signed in', (core) async {
    await core.open();
    expect(core.sockets, isEmpty);
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    expect(core.sockets, hasLength(1));
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    await core.done(core.session.signOut());
    expect(core.socket.closed, isTrue);
    await core.wait(hour);
    expect(core.sockets, hasLength(1));
  });

  coreTest('signing out during a slow handshake closes it at once, and what it says later is not heard', (core) async {
    core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
    core.server.handlers['POST /api/v1/session'] = (_) => json(200, member());
    await core.open(me: member());
    final slow = core.socket;
    await core.done(core.session.signOut());
    expect(slow.closed, isTrue);
    await core.done(core.session.signIn(email: 'a', password: 'b'));
    slow
      ..hello()
      ..say('session.ended')
      ..drop();
    await core.wait(second);
    expect(core.state, isA<SignedIn>());
    expect(core.sockets, hasLength(2));
    expect(core.socket.closed, isFalse);
  });

  group('the first hello of each connection', () {
    coreTest('reads what is on screen again, and the member, once', (core) async {
      core.server.handlers[_places] = (_) => json(200, <Object>[]);
      await core.open(me: member());
      core.show(householdPlacesProvider);
      await core.wait();
      expect((core.server.count(_places), core.server.count(_me)), (1, 1));
      core.socket
        ..hello()
        ..hello();
      await core.wait();
      expect((core.server.count(_places), core.server.count(_me)), (2, 2));
    });

    coreTest('counts with a field that this build does not know, and so does a later message', (core) async {
      core.server.handlers[_places] = (_) => json(200, <Object>[]);
      await core.open(me: member());
      core.show(householdPlacesProvider);
      await core.wait();
      core.socket.say('hello', {'version': 'dev', 'news': 1});
      await core.wait();
      expect((core.server.count(_places), core.server.count(_me)), (2, 2));
      // Without its hello, the try would have failed by now.
      await core.wait(LiveConnection.helloWithin + second);
      expect(core.sockets, hasLength(1));
      core.socket.say('places.changed', {
        'news': {'x': 1},
      });
      await core.wait();
      expect(core.server.count(_places), 3);
    });

    coreTest('starts a read on its way again, because that read can be older than the change', (core) async {
      final held = Held();
      core.server.handlers[_places] = held.call;
      await core.open(me: member());
      final places = core.show(householdPlacesProvider);
      await core.wait();
      core.socket.hello();
      await core.wait();
      expect(core.server.count(_places), 2);
      held.answerAt(1, json(200, [_place('home')]));
      await core.wait();
      held.answerAt(0, json(200, <Object>[]));
      await core.wait();
      expect(places.read().data!.home!.id, 'home');
    });

    coreTest('leaves a refused read as it is the first time, and asks again after a drop', (core) async {
      core.server.handlers[_places] = (_) => refusal(403, 'forbidden');
      await core.open(me: member());
      core.show(householdPlacesProvider);
      await core.wait();
      core.socket.hello();
      await core.wait();
      expect(core.server.count(_places), 1);
      core.socket.drop();
      await core.wait(second);
      core.socket.hello();
      await core.wait();
      expect(core.server.count(_places), 2);
    });

    coreTest('catches up even when the very first try failed', (core) async {
      core.server.handlers[_places] = (_) => refusal(403, 'forbidden');
      await core.open(me: member());
      core.show(householdPlacesProvider);
      await core.wait();
      core.socket.drop();
      await core.wait(second);
      core.socket.hello();
      await core.wait();
      expect(core.server.count(_places), 2);
    });
  });

  group('after a try that failed', () {
    coreTest('the member is read, and the pauses grow', (core) async {
      await core.open(me: member());
      for (final pause in [1, 2, 4, 8, 16, 30, 30]) {
        final (tries, reads) = (core.sockets.length, core.server.count(_me));
        core.socket.drop();
        await core.wait();
        expect(core.server.count(_me), reads + 1);
        var waited = 0;
        while (core.sockets.length == tries) {
          await core.wait(const Duration(milliseconds: 100));
          waited += 100;
        }
        expect(waited, inInclusiveRange(pause * 500, pause * 1000));
      }
    });

    coreTest('a session that is gone shows, and stops the tries', (core) async {
      await core.open(me: member());
      core.server.handlers[_me] = (_) => notSignedIn();
      core.socket.drop();
      await core.wait();
      expect(core.state, isA<SignedOut>());
      await core.wait(hour);
      expect(core.sockets, hasLength(1));
    });

    coreTest('ten seconds without hello are a failed try, and hello in time is not', (core) async {
      await core.open(me: member());
      await core.wait(const Duration(milliseconds: 9999));
      expect(core.socket.closed, isFalse);
      await core.wait(const Duration(milliseconds: 1));
      expect(core.socket.closed, isTrue);
      await core.wait(second);
      expect(core.sockets, hasLength(2));
      core.socket.hello();
      await core.wait(hour);
      expect(core.socket.closed, isFalse);
      expect(core.sockets, hasLength(2));
    });
  });

  coreTest('the pauses start over only after 30 seconds of a stable connection', (core) async {
    await core.open(me: member());
    Future<void> cycle(Duration open) async {
      core.socket.hello();
      await core.wait(open);
      core.socket.drop();
      await core.wait();
    }

    Future<bool> backWithin(Duration pause) async {
      final tries = core.sockets.length;
      await core.wait(pause);
      return core.sockets.length > tries;
    }

    await cycle(const Duration(seconds: 29));
    expect(await backWithin(second), isTrue);
    await cycle(const Duration(seconds: 29));
    expect(await backWithin(const Duration(milliseconds: 999)), isFalse);
    // A pause is drawn by chance, and can be the whole of its step.
    expect(await backWithin(const Duration(milliseconds: 1001)), isTrue);
    await cycle(const Duration(seconds: 29));
    expect(await backWithin(const Duration(milliseconds: 1999)), isFalse);
    expect(await backWithin(const Duration(milliseconds: 2001)), isTrue);
    await cycle(const Duration(seconds: 30));
    expect(await backWithin(second), isTrue);
  });

  coreTest('a message that breaks the contract or that this build does not know is ignored, and not logged', (
    core,
  ) async {
    final log = <String?>[];
    final before = debugPrint;
    debugPrint = (text, {wrapWidth}) => log.add(text);
    addTearDown(() => debugPrint = before);
    core.server.handlers[_places] = (_) => json(200, <Object>[]);
    await core.open(me: member());
    core.show(householdPlacesProvider);
    core.socket.hello();
    await core.wait();
    final requests = core.server.requests.length;
    for (final frame in ['{', '[]', 'null', 3, null, '{"type":"secret.kind","x":"secret"}', '{"type":"me.updated"}']) {
      core.socket.frame(frame);
    }
    core.socket.say('me.updated', {'me': 'secret'});
    await core.wait();
    debugPrint = before;
    expect(core.server.requests, hasLength(requests));
    expect(core.state, isA<SignedIn>());
    expect(core.socket.closed, isFalse);
    expect(log.join(), isNot(contains('secret')));
  });

  group('session.ended', () {
    coreTest('while the browser holds a new session of the same member: the window stays and connects again', (
      core,
    ) async {
      await core.open(me: member());
      core.socket.hello();
      await core.wait();
      core.server.handlers[_me] = (_) => json(200, member(version: 2));
      final before = core.server.count(_me);
      core.socket
        ..say('session.ended')
        ..say('session.ended');
      await core.wait();
      expect(core.server.count(_me), before + 1);
      expect(core.state.me!.version, 2);
      expect(core.sockets, hasLength(2));
      expect(core.sockets.first.closed, isTrue);
      core.socket.hello();
      await core.wait();
      expect(core.server.count(_me), before + 2);
    });

    coreTest('with nobody signed in: sign-in', (core) async {
      await core.open(me: member());
      core.server.handlers[_me] = (_) => notSignedIn();
      core.socket.say('session.ended');
      await core.wait();
      expect(core.state, isA<SignedOut>().having((s) => s.onPurpose, 'onPurpose', isFalse));
      await core.wait(hour);
      expect(core.sockets, hasLength(1));
    });

    coreTest('with somebody else signed in: sign-in', (core) async {
      await core.open(me: member());
      core.server.handlers[_me] = (_) => json(200, member(id: 'alex'));
      core.socket.say('session.ended');
      await core.wait();
      expect(core.state, isA<SignedOut>());
    });

    coreTest('with no answer in 10 seconds: the window stays and connects again once', (core) async {
      await core.open(me: member());
      core.socket.hello();
      await core.wait();
      core.server.handlers[_me] = Held().call;
      core.socket.say('session.ended');
      await core.wait(const Duration(milliseconds: 9999));
      expect(core.sockets, hasLength(1));
      await core.wait(const Duration(milliseconds: 1));
      expect(core.state, isA<SignedIn>());
      expect(core.sockets, hasLength(2));
    });

    coreTest('a question that is answered after the session changed ends nothing', (core) async {
      final held = Held();
      core.server.handlers['DELETE /api/v1/session'] = (_) => noContent();
      core.server.handlers['POST /api/v1/session'] = (_) => json(200, member(id: 'alex'));
      await core.open(me: member());
      core.server.handlers[_me] = held.call;
      core.socket.say('session.ended');
      await core.wait();
      await core.done(core.session.signOut());
      await core.done(core.session.signIn(email: 'a', password: 'b'));
      held.answer(json(200, member()));
      await core.wait();
      expect(core.state.me!.member.id, 'alex');
      expect(core.sockets, hasLength(2));
      expect(core.socket.closed, isFalse);
    });
  });

  coreTest('household.changed reads the member again, who carries the time zone', (core) async {
    await core.open(me: member());
    core.server.handlers[_me] = (_) => json(200, member(version: 2, timeZone: 'Test/Other'));
    core.socket.say('household.changed');
    await core.wait();
    expect(core.state.me!.household.timeZone, 'Test/Other');
  });

  coreTest('the window that comes back to the front reads what is on screen and older than its limit', (core) async {
    core.server.handlers[_places] = (_) => json(200, <Object>[]);
    await core.open(me: member());
    core.show(householdPlacesProvider);
    core.socket.hello();
    await core.wait();
    void lifecycle(AppLifecycleState state) => core.tester.binding.handleAppLifecycleStateChanged(state);
    void hide() => [AppLifecycleState.inactive, AppLifecycleState.hidden].forEach(lifecycle);
    void show() => [AppLifecycleState.inactive, AppLifecycleState.resumed].forEach(lifecycle);
    final reads = core.server.count(_places);
    hide();
    show();
    await core.wait();
    expect(core.server.count(_places), reads);
    hide();
    await core.wait(const Duration(minutes: 1));
    show();
    await core.wait();
    expect(core.server.count(_places), reads + 1);
  });
}

Map<String, Object?> _place(String id) => {'id': id, 'name': id};
