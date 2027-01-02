import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/api/server_message.dart';
import 'package:homeganizr/core/device/window.dart';
import 'package:homeganizr/core/household/members.dart';
import 'package:homeganizr/core/query/query_hub.dart';
import 'package:homeganizr/core/server/app_version.dart';
import 'package:homeganizr/core/server/server_check.dart';
import 'package:homeganizr/core/server/server_feature.dart';
import 'package:homeganizr/core/server/server_health.dart';
import 'package:homeganizr/core/server/server_origin.dart';
import 'package:homeganizr/core/server/server_record.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/design/design.dart';

import '../core/server/fake_vault.dart';
import '../features/house/members_entries.dart' show noor, sam;
import '../features/me/form_steps.dart' show isBusy;
import '../features/support.dart';
import '../features/things/places/entries.dart' show house, listPlaces;

const _health = 'GET /api/v1/health';
const _me = 'GET /api/v1/me';
const _own = '1.0.0';
const _title = 'This app is too old for the server';
const _serverTitle = 'This server is too old for the app';

/// A page in a browser that counts its reloads.
class _Page extends BrowserPage {
  final reloads = <int>[];
  @override
  bool get canReload => true;
  @override
  bool reload() {
    reloads.add(1);
    return true;
  }
}

Handler _tooOld([String needed = '1.2.0']) =>
    (_) => json(426, {'code': 'app_too_old', 'message': 'Server words.', 'minimum_app_version': needed});

Handler _healthOf(String minimum, {String version = 'dev'}) =>
    (_) => json(200, {'status': 'ok', 'version': version, 'minimum_app_version': minimum});

/// A server of the release [version] that works with this app.
Handler _server(String version) => _healthOf('0.0.1', version: version);

void main() {
  setUpAll(loadFonts);

  late FakeVault vault;
  late ServerRecord record;
  final page = _Page();
  setUp(page.reloads.clear);
  late Ref ref;
  final aRef = Provider<Ref>((ref) => ref);

  /// The app on a phone, whose member is signed in when a test asks for it.
  void phoneTest(String name, Future<void> Function(Core core) body, {String? own = _own}) => screenTest(
    name,
    (core) async {
      ref = core.container.read(aRef);
      await body(core);
    },
    size: phone,
    record: () {
      record = ServerRecord(vault = FakeVault())..moveTo(homeOrigin);
      return record..hear(record.carriedTo(Uri.parse(homeOrigin)), [
        '__Host-homeganizr_session=a1; Path=/; Secure',
        '__Host-homeganizr_devices=d1; Path=/; Secure',
      ]);
    },
    overrides: [
      appVersionProvider.overrideWithValue(own),
      serverCheckProvider.overrideWithValue((_) async => ServerAnswer.ready),
    ],
  );

  void webTest(String name, Future<void> Function(Core core) body, {Size size = computer}) => screenTest(
    name,
    (core) async {
      ref = core.container.read(aRef);
      await body(core);
    },
    size: size,
    overrides: [
      appVersionProvider.overrideWithValue(_own),
      browserPageProvider.overrideWithValue(page),
      stopsInBackgroundProvider.overrideWithValue(false),
    ],
  );

  void go(Core core, List<AppLifecycleState> states) =>
      states.forEach(core.tester.binding.handleAppLifecycleStateChanged);

  /// The block is there, alone, and stays silent whatever happens. Behind the screen for an old server, only the
  /// question about its health goes out.
  Future<void> expectBlocked(Core core, {String title = _title}) async {
    final mayAsk = {if (title == _serverTitle) _health};
    expect(find.text(title), findsOneWidget);
    expect(find.byType(Navigator), findsNothing);
    expect(byId('link.nav.now'), findsNothing);
    expect(isFocused(core.tester, 'heading.page'), isTrue);
    expect(core.sockets.where((socket) => !socket.closed), isEmpty);
    final (asked, sockets) = (core.server.requests.length, core.sockets.length);
    go(core, [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
    core.sleep(const Duration(hours: 30));
    go(core, [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await core.wait();
    await core.wait(const Duration(minutes: 10));
    unawaited(core.session.refresh());
    unawaited(core.session.chooseLanguage('fr'));
    core.container.read(queryHubProvider).connected(first: false);
    await core.wait();
    for (final send in [
      () => core.container.read(apiProvider).places.listPlaces(),
      () => sendAtOnce(ref, 'PUT', '/api/v1/places/order', body: const <String>[]),
    ]) {
      expect(await core.failureOf(send()), isA<NoAnswer>().having((e) => e.isCancelled, 'isCancelled', isTrue));
    }
    expect(core.server.requests.skip(asked).where((request) => !mayAsk.contains(request)), isEmpty);
    expect(core.sockets, hasLength(sockets));
    unawaited(core.session.chooseLanguage('en'));
    await core.wait();
    expect(find.text(title), findsOneWidget);
  }

  Future<void> tap(Core core, String id) async {
    await core.tester.ensureVisible(byId(id));
    await core.wait();
    await core.tester.tap(byId(id));
    await core.wait();
  }

  Future<void> type(Core core, String text) => core.tester.enterText(
    find.descendant(of: byId('field.address'), matching: find.byType(EditableText), skipOffstage: false),
    text,
  );

  group('at the start', () {
    for (final (who, me) in [('a member', member()), ('a visitor', null)]) {
      phoneTest('the health of the server stops the app of $who', (core) async {
        core.server.handlers[_health] = _healthOf('1.0.1');
        core.server.handlers[_me] = (_) => me == null ? notSignedIn() : json(200, me);
        // `openApp` greets a live connection, which this app has given up.
        await openApp(core, '/now');
        await expectBlocked(core);
        expect(core.server.count(_health), 1);
      });

      phoneTest('a refused request stops the app of $who, and health is not needed', (core) async {
        core.server.handlers[_me] = _tooOld();
        await openApp(core, '/now');
        await expectBlocked(core);
        expect(core.state, isA<SessionUnknown>());
      });
    }

    phoneTest('a server without a household can refuse it too', (core) async {
      core.server.handlers['GET /api/v1/setup'] = (_) => noContent();
      final health = Held();
      core.server.handlers[_health] = health.call;
      await openApp(core, '/now');
      expect(core.state, isA<NotSetUp>());
      health.answer(await _healthOf('1.0.1')(RequestOptions()));
      await core.wait();
      await expectBlocked(core);
    });

    // The live connection names a version, so the app asks once more when it knows none.
    for (final (name, answer, questions) in <(String, Handler, int)>[
      ('fails', (_) => json(503, null), 2),
      ('is no health', (_) => json(200, {'status': 'ok'}), 2),
      ('never comes', Held().call, 1),
      ('asks for this very version', _healthOf(_own), 1),
      ('asks for an older version', _healthOf('0.9.12'), 1),
    ]) {
      phoneTest('an answer that $name stops nothing', (core) async {
        core.server.handlers[_health] = answer;
        await openApp(core, '/now', me: member());
        await core.wait(const Duration(seconds: 70));
        expect(find.text(_title), findsNothing);
        expect(core.state, isA<SignedIn>());
        expect(core.server.count(_health), questions);
        for (final request in core.server.sent) {
          expect(request.headers[appVersionHeader], _own);
        }
      });
    }

    phoneTest('an app without a known version says nothing and is not stopped', own: null, (core) async {
      core.server.handlers[_health] = _healthOf('9.0.0');
      await openApp(core, '/now', me: member());
      await core.done(sendAtOnce(ref, 'GET', '/api/v1/me'));
      expect(find.text(_title), findsNothing);
      // Whether the server is a demo is asked all the same.
      expect(core.server.count(_health), 1);
      expect(core.server.sent.where((request) => request.headers.containsKey(appVersionHeader)), isEmpty);
    });
  });

  phoneTest('both ways to send name the version', (core) async {
    await openApp(core, '/now', me: member());
    core.server.sent.clear();
    await core.done(sendAtOnce(ref, 'GET', '/api/v1/me'));
    await core.done(core.container.read(apiProvider).session.getMe());
    expect(core.server.sent.map((request) => request.headers[appVersionHeader]), [_own, _own]);
  });

  group('later', () {
    phoneTest('a read stops the app, and the session is there at the next start', (core) async {
      core.server.handlers[listPlaces] = (_) => json(200, house);
      await openApp(core, '/things', me: member());
      core.server.handlers[listPlaces] = _tooOld();
      core.socket.say('places.changed');
      await core.wait();
      await expectBlocked(core);
      expect(core.state, isA<SignedIn>());
      await record.written;
      final next = await ServerRecord.open(vault, isInstalled: true, markInstalled: () async {});
      expect(next.carriedTo(Uri.parse(homeOrigin)).header, contains('a1'));
    });

    phoneTest('a write stops the app, also with a dialog open', (core) async {
      core.server.handlers[listPlaces] = (_) => json(200, house);
      await openApp(core, '/things', me: member());
      final context = core.tester.element(byId('heading.page'));
      unawaited(
        showConfirmation(
          context,
          id: 'any',
          barLabel: 'Any',
          title: 'Any question?',
          text: 'Any.',
          keepLabel: 'Keep',
          confirmLabel: 'Go',
          errorText: (_) => 'Any failure.',
          onConfirm: () async {},
        ),
      );
      await core.wait();
      expect(byId('dialog.any'), findsOneWidget);
      core.server.handlers['DELETE /api/v1/places/x'] = _tooOld();
      await core.failureOf(core.container.read(apiProvider).places.deletePlace(placeId: 'x'));
      await core.wait();
      expect(byId('dialog.any'), findsNothing);
      await expectBlocked(core);
    });

    phoneTest('a refused language stays chosen, for the newer app to save', (core) async {
      await openApp(core, '/now', me: member());
      core.server.handlers['PATCH /api/v1/me'] = _tooOld();
      await core.done(core.session.chooseLanguage('fr'));
      await core.wait();
      expect(find.textContaining('Cette appli'), findsWidgets);
      expect(core.storage.values.values.join(), contains('fr'));
    });
  });

  group('in a browser', () {
    for (final (name, size) in [('phone', phone), ('computer', computer)]) {
      webTest('it says to refresh, and does so once for two presses, on the $name', size: size, (core) async {
        core.server.handlers[_me] = _tooOld();
        final router = await openApp(core, '/tasks?who=me');
        expect(find.text('This app is version 1.0.0. The server needs version 1.2.0 or newer.'), findsOneWidget);
        expect(find.text('Refresh the page to load the newer version.'), findsOneWidget);
        expect(find.textContaining('Install'), findsNothing);
        expect(byId('button.too-old.server'), findsNothing);
        expect(addressOf(router), '/tasks?who=me');
        expectWordsApart(core.tester);
        expect(core.tester.widgetList<Title>(find.byType(Title)).last.title, contains(_title));
        await core.tester.tap(byId('button.too-old.refresh'));
        await core.tester.tap(byId('button.too-old.refresh'));
        expect(page.reloads, hasLength(1));
        await expectBlocked(core);
      });
    }
  });

  group('"Change the server"', () {
    for (final (who, me) in [('a member', member()), ('a visitor', null)]) {
      phoneTest('leads $who to the address and back, and the same address changes nothing', (core) async {
        await openApp(core, '/things', me: me);
        core.server.handlers[_me] = _tooOld();
        unawaited(core.session.refresh());
        await core.wait();
        expect(find.textContaining('Install the newer version'), findsOneWidget);
        expect(find.text('Server: home.example.test.'), findsOneWidget);
        expect(byId('button.too-old.refresh'), findsNothing);
        await expectBlocked(core);
        final asked = core.server.requests.length;

        for (final leave in [
          () => tap(core, 'link.back'),
          () async {
            await core.tester.binding.handlePopRoute();
            await core.wait();
          },
          () async {
            await type(core, 'home.example.test');
            await tap(core, 'button.server');
          },
        ]) {
          await tap(core, 'button.too-old.server');
          expect(find.text('Your server'), findsOneWidget);
          expect(find.text(_title), findsNothing);
          expect(isFocused(core.tester, 'heading.page'), isTrue);
          await leave();
          expect(find.text(_title), findsOneWidget);
          expect(find.text('Your server'), findsNothing);
        }
        expect(core.server.requests.skip(asked), isEmpty);
        await expectBlocked(core);
        // The server had ended the old session of the visitor before.
        expect(record.carriedTo(Uri.parse(homeOrigin)).header, contains(me == null ? 'd1' : 'a1'));
      });
    }

    phoneTest('to a server that works with this app opens it there', (core) async {
      core.server.handlers[_me] = _tooOld();
      final router = await openApp(core, '/now');
      await tap(core, 'button.too-old.server');
      core.server.handlers[_me] = (_) => notSignedIn();
      core.server.handlers[_health] = _healthOf(_own);
      core.server.sent.clear();
      await type(core, 'new.example');
      await tap(core, 'button.server');
      await core.wait();
      expect(record.origin, 'https://new.example');
      expect(addressOf(router), '/signin');
      expect(find.text(_title), findsNothing);
      expect(byId('button.signin'), findsOneWidget);
      // The old server hears nothing, and the new one gets nothing that was the old one's.
      expect(core.server.sent.map((request) => request.uri.origin).toSet(), {'https://new.example'});
      expect(core.server.sent.where((request) => request.headers.containsKey('cookie')), isEmpty);
      expect(core.server.sent.where((request) => request.path == '/api/v1/health'), hasLength(1));
    });

    phoneTest('to another server that is too new shows what that one needs', (core) async {
      core.server.handlers[_me] = _tooOld();
      await openApp(core, '/now');
      await tap(core, 'button.too-old.server');
      core.server.handlers[_me] = _tooOld('3.0.0');
      await type(core, 'new.example');
      await tap(core, 'button.server');
      await core.wait();
      expect(find.textContaining('needs version 3.0.0'), findsOneWidget);
      expect(find.text('Server: new.example.'), findsOneWidget);
      await expectBlocked(core);
    });

    phoneTest('a late refusal of the server before does not stop the new one', (core) async {
      final late = Held();
      core.server.handlers[_me] = late.call;
      await openApp(core, '/now');
      core.server.handlers[_me] = (_) => notSignedIn();
      record.moveTo('https://new.example');
      late.answer(await _tooOld()(RequestOptions()));
      await core.wait();
      expect(core.container.read(tooOldProvider), isNull);
      expect(find.text(_title), findsNothing);
    });
  });

  for (final scale in [1.35, 3.12]) {
    for (final code in ['en', 'fr', 'es']) {
      phoneTest('the words in $code stay apart with text $scale times as large', (core) async {
        core.tester.view.physicalSize = const Size(320, 4000);
        core.tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(core.tester.platformDispatcher.clearTextScaleFactorTestValue);
        unawaited(core.session.chooseLanguage(code));
        core.server.handlers[_me] = _tooOld();
        await openApp(core, '/now');
        expect(byId('button.too-old.server'), findsOneWidget);
        expectWordsApart(core.tester);
      });
    }
  }

  group('a server that is too old', () {
    for (final (who, me) in [('a member', member()), ('a visitor', null)]) {
      phoneTest('stops the app of $who, who reads both versions', (core) async {
        core.server.handlers[_health] = _server('v0.0.6');
        core.server.handlers[_me] = (_) => me == null ? notSignedIn() : json(200, me);
        await openApp(core, '/now');
        expect(find.text('The server is version 0.0.6. This app works with version 0.0.7 or newer.'), findsOneWidget);
        expect(find.text('The person who runs the server can upgrade it.'), findsOneWidget);
        expect(find.text('Server: home.example.test.'), findsOneWidget);
        expectWordsApart(core.tester);
        await expectBlocked(core, title: _serverTitle);
      });
    }

    for (final (name, answer) in <(String, Handler)>[
      ('is the oldest that works', _server('0.0.7')),
      ('is a later release', _server('v0.0.9')),
      ('is a development build', _server('dev')),
      ('is a pre-release', _server('0.0.6-rc.1')),
      ('does not answer', Held().call),
      ('fails', (_) => json(503, null)),
    ]) {
      phoneTest('a server that $name stops nothing', (core) async {
        core.server.handlers[_health] = answer;
        await openApp(core, '/now', me: member());
        await core.wait(const Duration(seconds: 70));
        expect(find.text(_serverTitle), findsNothing);
        expect(core.state, isA<SignedIn>());
      });
    }

    // The first release answers without the oldest app it works with, so its answer is no `Health`.
    phoneTest('the first release of the server stops the app too', (core) async {
      core.server.handlers[_health] = (_) => json(200, {'status': 'ok', 'version': '0.0.1'});
      await openApp(core, '/now', me: member());
      expect(find.textContaining('The server is version 0.0.1.'), findsOneWidget);
      await expectBlocked(core, title: _serverTitle);
    });

    phoneTest('an app that is too old for it says that instead', (core) async {
      core.server.handlers[_health] = _healthOf('1.0.1', version: '0.0.6');
      await openApp(core, '/now', me: member());
      expect(find.text(_serverTitle), findsNothing);
      await expectBlocked(core);
    });

    Future<void> back(Core core) async {
      go(core, [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
      go(core, [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await core.wait();
    }

    for (final (name, ask) in <(String, Future<void> Function(Core))>[
      ('"Try again"', (core) => tap(core, 'button.server-too-old.retry')),
      ('coming back to the app', back),
    ]) {
      phoneTest('after an upgrade, $name carries on with the same session and screen', (core) async {
        core.server.handlers[listPlaces] = (_) => json(200, house);
        core.server.handlers[_health] = _server('0.0.6');
        final router = await openApp(core, '/things', me: member());
        await ask(core);
        expect(find.text(_serverTitle), findsOneWidget);
        expect(core.sockets.where((socket) => !socket.closed), isEmpty);

        core.server.handlers[_health] = _server('0.0.7');
        await ask(core);
        await core.wait();
        expect(find.text(_serverTitle), findsNothing);
        expect(core.state, isA<SignedIn>());
        expect(addressOf(router), '/things');
        expect(byId('heading.page'), findsOneWidget);
        expect(core.sockets.where((socket) => !socket.closed), hasLength(1));
        expect(record.carriedTo(Uri.parse(homeOrigin)).header, contains('a1'));
      });
    }

    phoneTest('after an upgrade, a question about the session that was held back is asked', (core) async {
      final me = Held();
      core.server.handlers[_me] = me.call;
      core.server.handlers[_health] = _server('0.0.6');
      await openApp(core, '/now');
      // The app would go on to ask whether the server is set up, and may not.
      me.answer(notSignedIn());
      await core.wait();
      expect(core.state, isA<SessionUnknown>());

      core.server.handlers[_health] = _server('0.0.7');
      core.server.handlers[_me] = (_) => json(200, member());
      await tap(core, 'button.server-too-old.retry');
      await core.wait();
      expect(core.state, isA<SignedIn>());
      expect(find.text(_serverTitle), findsNothing);
    });

    phoneTest('after an upgrade, a read that was held back is asked again by itself', (core) async {
      const members = 'GET /api/v1/members';
      core.server.handlers[members] = (_) => json(200, [sam, noor]);
      // The server says who is signed in only after it has said that it is too old, so the read never left.
      final me = Held();
      core.server.handlers[_me] = me.call;
      core.server.handlers[_health] = _server('0.0.6');
      final read = core.show(householdMembersProvider);
      await openApp(core, '/now');
      me.answer(json(200, member()));
      await core.wait();
      expect(core.state, isA<SignedIn>());
      expect(core.server.count(members), 0);
      expect(read.read().failure, isA<NoAnswer>());

      core.server.handlers[_me] = (_) => json(200, member());
      core.server.handlers[_health] = _server('0.0.7');
      await tap(core, 'button.server-too-old.retry');
      await core.wait();
      // The live connection has not said anything yet.
      expect(read.read().data, hasLength(2));
      core.socket.hello('0.0.7');
      await core.wait();
      expect(read.read().data, hasLength(2));
      expect(read.read().failure, isNull);
    });

    phoneTest('"Try again" is busy until the question that was on its way has its answer', (core) async {
      core.server.handlers[_health] = _server('0.0.6');
      await openApp(core, '/now', me: member());
      final held = Held();
      core.server.handlers[_health] = held.call;
      await back(core);
      expect(held.waiting, 1);
      await tap(core, 'button.server-too-old.retry');
      expect(isBusy(core, 'server-too-old.retry'), isTrue);
      expect(held.waiting, 1);
      held.answer(await _server('0.0.6')(RequestOptions()));
      await core.wait();
      expect(isBusy(core, 'server-too-old.retry'), isFalse);
      expect(find.text(_serverTitle), findsOneWidget);
    });

    phoneTest('"Try again" gives up a question that died on its way, and asks a new one by itself', (core) async {
      core.server.handlers[_health] = _server('0.0.6');
      await openApp(core, '/now', me: member());
      core.server.handlers[_health] = Held().call;
      await back(core);
      await tap(core, 'button.server-too-old.retry');
      await core.wait(Session.patience - const Duration(seconds: 1));
      expect(isBusy(core, 'server-too-old.retry'), isTrue);
      core.server.handlers[_health] = _server('0.0.7');
      await core.wait(const Duration(seconds: 1));
      expect(find.text(_serverTitle), findsNothing);
    });

    phoneTest('"Try again" gives up its own question without an answer, and can then be pressed again', (core) async {
      core.server.handlers[_health] = _server('0.0.6');
      await openApp(core, '/now', me: member());
      core.server.handlers[_health] = Held().call;
      final asked = core.server.count(_health);
      await tap(core, 'button.server-too-old.retry');
      await core.wait(Session.patience);
      expect(isBusy(core, 'server-too-old.retry'), isFalse);
      expect(core.server.count(_health), asked + 1);
      core.server.handlers[_health] = _server('0.0.7');
      await tap(core, 'button.server-too-old.retry');
      expect(find.text(_serverTitle), findsNothing);
    });

    for (final (name, before, after) in [('too old', '0.0.6', '0.0.9'), ('new enough', '0.0.9', '0.0.6')]) {
      phoneTest('a late answer of a server that is $name changes nothing once the member has left it', (core) async {
        final late = Held();
        core.server.handlers[_health] = late.call;
        await openApp(core, '/now');
        core.server.handlers[_health] = _server(after);
        record.moveTo('https://new.example');
        await core.wait();
        late.answer(await _server(before)(RequestOptions()));
        await core.wait();
        expect(core.container.read(serverTooOldProvider), after == '0.0.6' ? after : null);
        expect(core.container.read(serverHealthProvider)?.version, after);
        expect(find.text(_serverTitle), after == '0.0.6' ? findsOneWidget : findsNothing);
      });
    }

    for (final (who, me) in [('a member', member()), ('a visitor', null)]) {
      phoneTest('"Change the server" leads $who to the address and back, and to a server that works', (core) async {
        core.server.handlers[_health] = _server('0.0.6');
        final router = await openApp(core, '/now', me: me);
        await tap(core, 'button.server-too-old.server');
        expect(find.text('Your server'), findsOneWidget);
        await tap(core, 'link.back');
        expect(find.text(_serverTitle), findsOneWidget);

        await tap(core, 'button.server-too-old.server');
        core.server.handlers[_me] = (_) => notSignedIn();
        core.server.handlers[_health] = _server('0.0.9');
        await type(core, 'new.example');
        await tap(core, 'button.server');
        await core.wait();
        expect(record.origin, 'https://new.example');
        expect(addressOf(router), '/signin');
        expect(find.text(_serverTitle), findsNothing);
      });
    }

    webTest('in a browser there is no other server to go to', (core) async {
      core.server.handlers[_health] = _server('0.0.6');
      await openApp(core, '/now', me: member());
      expect(byId('button.server-too-old.retry'), findsOneWidget);
      expect(byId('button.server-too-old.server'), findsNothing);
      expect(find.textContaining('Server:'), findsNothing);
      await expectBlocked(core, title: _serverTitle);
    });
  });
}
