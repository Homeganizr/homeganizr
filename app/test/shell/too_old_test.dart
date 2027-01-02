import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/api/api.dart';
import 'package:homeganizr/core/api/server_message.dart';
import 'package:homeganizr/core/device/window.dart';
import 'package:homeganizr/core/query/query_hub.dart';
import 'package:homeganizr/core/server/app_version.dart';
import 'package:homeganizr/core/server/server_check.dart';
import 'package:homeganizr/core/server/server_origin.dart';
import 'package:homeganizr/core/server/server_record.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/design/design.dart';

import '../core/server/fake_vault.dart';
import '../features/support.dart';
import '../features/things/places/entries.dart' show house, listPlaces;

const _health = 'GET /api/v1/health';
const _me = 'GET /api/v1/me';
const _own = '1.0.0';
const _title = 'This app is too old for the server';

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

Handler _healthOf(String minimum) =>
    (_) => json(200, {'status': 'ok', 'version': 'dev', 'minimum_app_version': minimum});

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

  /// The block is there, alone, and stays silent whatever happens.
  Future<void> expectBlocked(Core core) async {
    expect(find.text(_title), findsOneWidget);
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
    expect(core.server.requests.skip(asked), isEmpty);
    expect(core.sockets, hasLength(sockets));
    unawaited(core.session.chooseLanguage('en'));
    await core.wait();
    expect(find.text(_title), findsOneWidget);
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
}
