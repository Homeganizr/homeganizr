import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/api/gen/homeganizr_api.dart' show Item, Language, Place, SetupRequest;
import 'package:homeganizr/core/api/server_message.dart';
import 'package:homeganizr/core/household/places.dart';
import 'package:homeganizr/core/household/today.dart';
import 'package:homeganizr/core/query/write.dart';
import 'package:homeganizr/core/server/server_origin.dart';
import 'package:homeganizr/core/server/server_record.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/core/session/session_epoch.dart';
import 'package:homeganizr/features/auth/typed_email.dart';
import 'package:homeganizr/features/things/pictures/picture_writes.dart';
import 'package:homeganizr/features/things/pictures/pictures.dart';
import 'package:homeganizr/features/things/pictures/uploads.dart';
import 'package:homeganizr/features/things/places/place_writes.dart';

import '../../features/things/pictures/support.dart' show png;
import '../../features/two_step_entries.dart';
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

  phoneTest('a second step keeps its cookie in memory, and the session starts with the code', (core) async {
    const step = '__Host-homeganizr_second_step';
    core.server.handlers[_signIn] = (_) => _with(secondStep(), ['$step=s1; $_safe']);
    await core.open();
    SecondStepNeeded? needed;
    await core.done(
      core.session
          .signIn(email: 'a', password: 'b')
          .then<void>((_) {}, onError: (Object e) => needed = e as SecondStepNeeded),
    );
    expect(needed?.proof, theProof);
    expect('$needed ${needed?.message}', isNot(contains(theProof)));
    expect(core.state, isA<SignedOut>());
    expect(sent(), '$step=s1');
    await record.written;
    expect(vault.text, isNot(contains('s1')));

    Object? carried;
    core.server.handlers[secondStepRequest] = (request) {
      carried = request.headers['cookie'];
      return _with(json(200, member()), ['$_cookie=a1; $_safe', '$step=; Max-Age=0; $_safe']);
    };
    expect(await core.done(core.session.completeSignIn(proof: theProof, code: '123456')), isTrue);
    expect(carried, '$step=s1');
    expect(core.state, isA<SignedIn>());
    expect(sent(), '$_cookie=a1');
    expect(vault.held, {'origin': homeOrigin, 'session': 'a1'});
  });

  phoneTest('a first step at the server before leads to no second step', (core) async {
    final held = Held();
    core.server.handlers[_signIn] = held.call;
    await core.open();
    final entered = core.session.signIn(email: 'a', password: 'b');
    await core.wait();
    record.moveTo('https://other.example');
    held.answer(_with(secondStep(), ['__Host-homeganizr_second_step=s1; $_safe']));
    expect(await core.done(entered), isFalse);
    expect(record.carriedTo(Uri.parse('https://other.example/api/v1/me')).header, isNull);
  });

  phoneTest('a question that finds the household which this phone sets up does not end its session', (core) async {
    core.server.handlers['GET /api/v1/setup'] = (_) => noContent();
    await core.open();
    expect(core.state, isA<NotSetUp>());
    final asked = Held();
    core.server.handlers['GET /api/v1/setup'] = asked.call;
    core.session.windowShown();
    await core.wait();
    final answer = Held();
    core.server.handlers['POST /api/v1/setup'] = answer.call;
    final entered = core.session.setUp(
      const SetupRequest(code: 'c', name: 'Sam', email: 'a', password: 'b', timeZone: 'UTC', language: Language.en),
    );
    await core.wait();
    asked.answer(refusal(404, 'not_found'));
    await core.wait();
    answer.answer(_with(json(201, member()), ['$_cookie=a1; $_safe']));
    expect(await core.done(entered), isTrue);
    await core.wait();
    expect(core.state, isA<SignedIn>());
    expect(sent(), '$_cookie=a1');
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

  group('another server while a request is on its way', () {
    const other = 'https://other.example';

    Iterable<String> signInsTo(Core core) =>
        core.server.sent.where((request) => request.method == 'POST').map((request) => request.uri.origin);

    phoneTest('a password that waits for a sign-out never goes to it', (core) async {
      await signIn(core);
      final signingOut = Held();
      core.server.handlers[_signOut] = signingOut.call;
      final leaving = core.session.signOut();
      await core.wait();
      core.socket.say('session.ended');
      await core.wait();
      expect(core.state, isA<SignedOut>());

      core.server.sent.clear();
      final entered = core.session.signIn(email: 'a', password: 'secret of the first');
      await core.wait();
      expect(signInsTo(core), isEmpty);
      core.server.handlers[_me] = (_) => notSignedIn();
      record.moveTo(other);
      signingOut.answer(noContent());
      expect(await core.done(entered), isFalse);
      await core.done(leaving);
      await core.wait();
      expect(signInsTo(core), isEmpty);
      expect(core.server.sent.where((request) => '${request.data}'.contains('secret of the first')), isEmpty);
    });

    phoneTest('a sign-in there waits for nothing of the one before, whose late answer signs nobody in', (core) async {
      final signingIn = Held();
      core.server.handlers[_signIn] = signingIn.call;
      await core.open();
      final first = core.session.signIn(email: 'a', password: 'b');
      await core.wait();
      record.moveTo(other);
      await core.wait();

      final second = core.session.signIn(email: 'c', password: 'd');
      await core.wait();
      expect(signInsTo(core), [homeOrigin, other]);

      signingIn.answer(_with(json(200, member()), ['$_cookie=a1; $_safe']));
      expect(await core.done(first), isFalse);
      expect(core.state, isA<SignedOut>());
      // The end of the first has not freed the slot of the second.
      expect(await core.done(core.session.signIn(email: 'c', password: 'd')), isFalse);
      expect(signInsTo(core), hasLength(2));

      signingIn.answer(_with(json(200, member(id: 'alex')), ['$_cookie=b2; $_safe']));
      expect(await core.done(second), isTrue);
      expect(core.state.me?.member.id, 'alex');
      expect(sent(), isNull);
    });

    phoneTest('a sign-in there does not wait for a sign-out of the one before, nor lose its own slot to it', (
      core,
    ) async {
      await signIn(core);
      final signingOut = Held();
      core.server.handlers[_signOut] = signingOut.call;
      unawaited(core.session.signOut());
      await core.wait();
      core.server.handlers[_me] = (_) => notSignedIn();
      record.moveTo(other);
      await core.wait();
      expect(core.session.isSigningOut, isFalse);
      core.server.sent.clear();
      core.server.handlers[_signIn] = (_) => json(200, member(id: 'alex'));
      expect(await core.done(core.session.signIn(email: 'c', password: 'd')), isTrue);
      expect(signInsTo(core), [other]);

      // The second sign-out waits for its own answer, not for the end of the first.
      unawaited(core.session.signOut());
      await core.wait();
      core.socket.say('session.ended');
      signingOut.answer(noContent());
      await core.wait();
      final again = core.session.signIn(email: 'c', password: 'd');
      await core.wait();
      expect(signInsTo(core), hasLength(1));
      signingOut.answer(noContent());
      await core.done(again);
      expect(signInsTo(core), hasLength(2));
    });

    phoneTest('a write that waits for its turn, and a picture that waits for its item, are not sent', (core) async {
      await signIn(core);
      final turn = Held();
      core.server.handlers['PATCH /api/v1/places/p1'] = turn.call;
      final writes = core.container.read(placeWritesProvider);
      final waiting = [writes.rename('p1', 'Shed'), writes.rename('p1', 'Shed of the first')];
      final upload = core.container.read(uploadsProvider).start();
      await core.wait();
      expect(turn.waiting, 1);
      core.server.handlers[_me] = (_) => notSignedIn();
      final sameSession = core.container.read(sessionEpochProvider).mark();
      record.moveTo(other);
      // At once, before any frame.
      expect(sameSession(), isFalse);
      turn.answer(noContent());
      final picture = core.container
          .read(pictureWritesProvider)
          .sendItemPicture('i1', PickedPicture(png), upload: upload);
      expect(await core.done(waiting.last), isA<Dropped<Place>>());
      expect(await core.done(picture), isA<Dropped<Item>>());
      expect(
        core.server.sent.where((request) => request.uri.origin == other).map((request) => request.method).toSet(),
        {'GET'},
      );
    });

    phoneTest('the email typed at sign-in is not offered to it', (core) async {
      await core.open();
      core.container.read(typedEmailProvider.notifier).keep('sam@example.test');
      record.moveTo(other);
      expect(core.container.read(typedEmailProvider), isEmpty);
    });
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
