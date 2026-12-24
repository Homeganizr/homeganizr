import 'dart:ui';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/api/server_message.dart';
import 'package:homeganizr/core/l10n/language.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/core/session/session_epoch.dart';

import '../support.dart';

const _me = 'GET /api/v1/me';
const _signIn = 'POST /api/v1/session';
const _signOut = 'DELETE /api/v1/session';

void main() {
  Future<bool> signIn(Core core) => core.session.signIn(email: 'sam@example.test', password: 'secret');
  Future<void> places(Core core) =>
      core.container.read(apiProvider).places.listPlaces().then<void>((_) {}, onError: (Object _) {});
  Matcher signedInAs(String id) => isA<SignedIn>().having((s) => s.me.member.id, 'member', id);
  Locale language(Core core) => core.container.read(currentLanguageProvider);

  group('who is signed in', () {
    coreTest('is unknown, then the member', (core) async {
      final held = Held();
      core.server.handlers[_me] = held.call;
      await core.open();
      expect(core.state, isA<SessionUnknown>().having((s) => s.failed, 'failed', isFalse));
      held.answer(json(200, member()));
      await core.wait();
      expect(core.state, signedInAs('sam'));
    });

    coreTest('is nobody on a 401, and that is not on purpose', (core) async {
      await core.open();
      expect(core.state, isA<SignedOut>().having((s) => s.onPurpose, 'onPurpose', isFalse));
      expect(core.sockets, isEmpty);
    });

    coreTest('stays unknown when the server cannot say, and can be asked again', (core) async {
      core.server.handlers[_me] = (_) => json(500, {'code': 'internal', 'message': 'Oops.'});
      await core.open();
      expect(core.state, isA<SessionUnknown>().having((s) => s.failed, 'failed', isTrue));
      core.server.handlers[_me] = (_) => json(200, member());
      await core.done(core.session.refresh());
      expect(core.state, signedInAs('sam'));
    });

    coreTest('a failed read leaves a member where they are', (core) async {
      await core.open(me: member());
      core.server.handlers[_me] = (_) => json(503, {'code': 'unavailable', 'message': 'Later.'});
      await core.done(core.session.refresh());
      expect(core.state, signedInAs('sam'));
    });

    coreTest('is asked again when the window comes back after a minute, not before', (core) async {
      await core.open(me: member());
      core.socket.hello();
      await core.wait();
      core.session.windowShown();
      await core.wait();
      expect(core.server.count(_me), 2);
      await core.wait(const Duration(minutes: 1));
      core.session.windowShown();
      await core.wait();
      expect(core.server.count(_me), 3);
    });
  });

  group('signing in', () {
    coreTest('starts a session', (core) async {
      core.server.handlers[_signIn] = (_) => json(200, member());
      await core.open();
      expect(await core.done(signIn(core)), isTrue);
      expect(core.state, signedInAs('sam'));
    });

    coreTest('two presses send one request', (core) async {
      final held = Held();
      core.server.handlers[_signIn] = held.call;
      await core.open();
      final first = signIn(core);
      expect(await core.done(signIn(core)), isFalse);
      await core.wait();
      held.answer(json(200, member()));
      expect(await core.done(first), isTrue);
      expect(core.server.count(_signIn), 1);
    });

    coreTest('a refusal reaches the caller, starts nothing and frees the slot', (core) async {
      core.server.handlers[_signIn] = (_) => refusal(401, 'bad_credentials');
      await core.open();
      expect(await core.failureOf(signIn(core)), isA<ServerMessage>());
      expect(core.state, isA<SignedOut>());
      core.server.handlers[_signIn] = (_) => json(200, member());
      expect(await core.done(signIn(core)), isTrue);
    });

    coreTest('gives up a question about who is signed in, whose late 401 then ends nothing', (core) async {
      final held = Held();
      core.server.handlers[_me] = held.call;
      core.server.handlers[_signIn] = (_) => json(200, member());
      await core.open();
      await core.done(signIn(core));
      held.answer(notSignedIn());
      await core.wait();
      expect(core.state, signedInAs('sam'));
    });

    coreTest('a late answer about the member before does not replace the new one', (core) async {
      final held = Held();
      core.server.handlers[_me] = held.call;
      core.server.handlers[_signIn] = (_) => json(200, member(id: 'alex'));
      await core.open();
      await core.done(signIn(core));
      held.answer(json(200, member(version: 9)));
      await core.wait();
      expect(core.state, signedInAs('alex'));
    });

    coreTest('accepts a lower version than the session before', (core) async {
      core.server.handlers[_signIn] = (_) => json(200, member(version: 2));
      core.server.handlers[_signOut] = (_) => noContent();
      await core.open(me: member(version: 7));
      await core.done(core.session.signOut());
      await core.done(signIn(core));
      expect(core.state.me!.version, 2);
    });
  });

  group('a 401 "not signed in" to any request', () {
    coreTest('ends the session', (core) async {
      core.server.handlers['GET /api/v1/places'] = (_) => notSignedIn();
      await core.open(me: member());
      await core.done(places(core));
      expect(core.state, isA<SignedOut>().having((s) => s.onPurpose, 'onPurpose', isFalse));
      expect(core.sockets.single.closed, isTrue);
    });

    coreTest('ends nothing when the request was sent in an earlier session', (core) async {
      final held = Held();
      core.server.handlers['GET /api/v1/places'] = held.call;
      core.server.handlers[_signOut] = (_) => noContent();
      core.server.handlers[_signIn] = (_) => json(200, member());
      await core.open(me: member());
      final late = places(core);
      await core.wait();
      await core.done(core.session.signOut());
      await core.done(signIn(core));
      held.answer(notSignedIn());
      await core.done(late);
      expect(core.state, signedInAs('sam'));
    });

    coreTest('another 401 ends nothing', (core) async {
      core.server.handlers['GET /api/v1/places'] = (_) => refusal(401, 'bad_credentials');
      await core.open(me: member());
      await core.done(places(core));
      expect(core.state, signedInAs('sam'));
    });
  });

  group('signing out', () {
    coreTest('ends the session on purpose', (core) async {
      core.server.handlers[_signOut] = (_) => noContent();
      await core.open(me: member());
      await core.done(core.session.signOut());
      expect(core.state, isA<SignedOut>().having((s) => s.onPurpose, 'onPurpose', isTrue));
    });

    coreTest('two presses send one request', (core) async {
      final held = Held();
      core.server.handlers[_signOut] = held.call;
      await core.open(me: member());
      final both = [core.session.signOut(), core.session.signOut()];
      await core.wait();
      held.answer(noContent());
      await core.done(Future.wait(both));
      expect(core.server.count(_signOut), 1);
    });

    coreTest('that fails says so, keeps the member, and leaves no memory of a purpose', (core) async {
      await core.open(me: member());
      expect(await core.failureOf(core.session.signOut()), isA<NoAnswer>());
      expect(core.state, signedInAs('sam'));
      core.server.handlers['GET /api/v1/places'] = (_) => notSignedIn();
      await core.done(places(core));
      expect(core.state, isA<SignedOut>().having((s) => s.onPurpose, 'onPurpose', isFalse));
    });

    coreTest('is given up after 10 seconds', (core) async {
      core.server.handlers[_signOut] = Held().call;
      await core.open(me: member());
      Object? failure;
      final done = core.session.signOut().catchError((Object error) => failure = error);
      await core.wait(const Duration(seconds: 9));
      expect(failure, isNull);
      await core.wait(const Duration(seconds: 1));
      await core.done(done);
      expect(failure, isA<NoAnswer>());
      expect(core.state, signedInAs('sam'));
    });

    coreTest('session.ended before the answer ends it at once, without a question, and the answer changes nothing', (
      core,
    ) async {
      final held = Held();
      core.server.handlers[_signOut] = held.call;
      await core.open(me: member());
      final done = core.session.signOut();
      await core.wait();
      core.socket.say('session.ended');
      expect(core.state, isA<SignedOut>().having((s) => s.onPurpose, 'onPurpose', isTrue));
      expect(core.server.count(_me), 1);
      held.answer(json(500, {'code': 'internal', 'message': 'Oops.'}));
      await core.done(done);
      expect(core.state, isA<SignedOut>());
    });

    coreTest('a sign-in waits for its answer, which does not end the new session', (core) async {
      final held = Held();
      core.server.handlers[_signOut] = held.call;
      core.server.handlers[_signIn] = (_) => json(200, member(id: 'alex'));
      await core.open(me: member());
      final leaving = core.session.signOut();
      await core.wait();
      core.socket.say('session.ended');
      final entering = signIn(core);
      await core.wait();
      expect(core.server.count(_signIn), 0);
      held.answer(noContent());
      await core.done(leaving);
      await core.done(entering);
      expect(core.state, signedInAs('alex'));
    });
  });

  group('copies of the member', () {
    coreTest('an older one that comes late is dropped, from the socket and from a read', (core) async {
      await core.open(me: member(version: 3, language: 'es'));
      core.socket.say('me.updated', {'me': member(version: 2, language: 'fr')});
      expect(core.state.me!.version, 3);
      core.server.handlers[_me] = (_) => json(200, member(version: 1));
      await core.done(core.session.refresh());
      expect(core.state.me!.version, 3);
      expect(language(core), const Locale('es'));
    });

    coreTest('a newer one wins over a read that started before it and is answered after it', (core) async {
      await core.open(me: member());
      final held = Held();
      core.server.handlers[_me] = held.call;
      final read = core.session.refresh();
      await core.wait();
      core.socket.say('me.updated', {'me': member(version: 3, language: 'fr')});
      held.answer(json(200, member(version: 2)));
      await core.done(read);
      expect(core.state.me!.version, 3);
    });

    coreTest('the same one again changes nothing', (core) async {
      await core.open(me: member());
      final before = core.state;
      core.socket.say('me.updated', {'me': member()});
      expect(core.state, same(before));
    });

    coreTest('a message about somebody else is ignored', (core) async {
      await core.open(me: member());
      core.socket.say('me.updated', {'me': member(id: 'alex', version: 9)});
      expect(core.state, signedInAs('sam'));
    });

    coreTest('a read that finds somebody else starts a new session', (core) async {
      await core.open(me: member(version: 5));
      final epoch = core.container.read(sessionEpochProvider).number;
      core.server.handlers[_me] = (_) => json(200, member(id: 'alex'));
      await core.done(core.session.refresh());
      expect(core.state, signedInAs('alex'));
      expect(core.container.read(sessionEpochProvider).number, greaterThan(epoch));
      expect(core.sockets.first.closed, isTrue);
      expect(core.sockets, hasLength(2));
    });
  });

  group('the language', () {
    coreTest('is the one that the device remembers until sign-in, and then the one of the account', (core) async {
      core.server.handlers[_signIn] = (_) => json(200, member(language: 'fr'));
      await core.open();
      expect(language(core), const Locale('es'));
      await core.done(signIn(core));
      expect(language(core), const Locale('fr'));
      expect(core.storage.values[languageKey], 'fr');
      expect(core.server.sent.last.headers['Accept-Language'], isNot('en'));
    }, stored: {languageKey: 'es'});

    coreTest('ignores a remembered value that is not a language of the app', (core) async {
      expect(language(core), const Locale('en'));
    }, stored: {languageKey: 'klingon'});

    coreTest('a choice before sign-in is remembered on the device, and an unknown one is not', (core) async {
      core.container.read(currentLanguageProvider.notifier)
        ..choose('fr')
        ..choose('klingon');
      expect(language(core), const Locale('fr'));
      expect(core.storage.values, {languageKey: 'fr'});
    });

    coreTest('follows the account when it changes on another device', (core) async {
      await core.open(me: member());
      core.socket.say('me.updated', {'me': member(version: 2, language: 'es')});
      expect(language(core), const Locale('es'));
    });
  });

  coreTest('a write can ask whether its session is still open', (core) async {
    core.server.handlers[_signOut] = (_) => noContent();
    await core.open(me: member());
    final sameSession = core.container.read(sessionEpochProvider).mark();
    expect(sameSession(), isTrue);
    await core.done(core.session.signOut());
    expect(sameSession(), isFalse);
  });

  coreTest('no request carries a token that the app put there', (core) async {
    await core.open(me: member());
    final headers = core.server.sent.single.headers.keys.map((name) => name.toLowerCase());
    expect(headers, isNot(anyElement(anyOf('cookie', 'authorization'))));
    expect(core.server.sent.single, isA<RequestOptions>());
  });
}
