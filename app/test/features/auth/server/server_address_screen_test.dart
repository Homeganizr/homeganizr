import 'dart:async';

import 'package:dio/dio.dart' show RequestOptions;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/server/server_check.dart';
import 'package:homeganizr/core/server/server_origin.dart';
import 'package:homeganizr/core/server/server_record.dart';

import '../../../core/server/fake_vault.dart';
import '../../support.dart';

void main() {
  setUpAll(loadFonts);

  late FakeVault vault;
  late ServerRecord record;
  late List<String> asked;
  late FutureOr<ServerAnswer> Function() answer;

  void phoneTest(String name, Future<void> Function(Core core) body, {String? origin}) {
    screenTest(
      name,
      (core) async {
        asked = [];
        answer = () => ServerAnswer.ready;
        await body(core);
      },
      size: phone,
      record: () {
        record = ServerRecord(vault = FakeVault());
        if (origin != null) record.moveTo(origin);
        return record;
      },
      overrides: [
        serverCheckProvider.overrideWithValue((origin) async {
          asked.add(origin);
          return answer();
        }),
      ],
    );
  }

  Future<void> type(Core core, String text) => core.tester.enterText(
    find.descendant(of: byId('field.address'), matching: find.byType(EditableText), skipOffstage: false),
    text,
  );

  Future<void> press(Core core, String id) async {
    await core.tester.ensureVisible(byId(id));
    await core.wait();
    await core.tester.tap(byId(id));
    await core.wait();
  }

  for (final path in ['/', '/now', '/signin', '/things']) {
    phoneTest('the first start at $path asks for the address, and nothing else', (core) async {
      final router = await openApp(core, path);
      expect(addressOf(router), '/server');
      expect(find.text('Your server'), findsOneWidget);
      expect(byId('link.back'), findsNothing);
      expect(core.server.requests, isEmpty);
      expect(core.sockets, isEmpty);
    });
  }

  phoneTest('an address that answers is kept, and sign-in follows, with the server and the way to change it', (
    core,
  ) async {
    final router = await openApp(core, '/');
    final waits = Completer<ServerAnswer>();
    answer = () => waits.future;
    await type(core, 'Home.example.org');
    await core.tester.ensureVisible(byId('button.server'));
    await core.wait();
    // Two presses, then Enter: one question.
    await core.tester.tap(byId('button.server'));
    await core.tester.tap(byId('button.server'));
    await core.tester.testTextInput.receiveAction(TextInputAction.go);
    await core.wait();
    expect(asked, ['https://home.example.org']);
    expect(record.origin, isNull);
    waits.complete(ServerAnswer.ready);
    await core.wait();
    expect(record.origin, 'https://home.example.org');
    await core.wait();
    expect(addressOf(router), '/signin');
    expect(vault.held, {'origin': 'https://home.example.org'});
    expect(find.textContaining('Server: home.example.org.', findRichText: true), findsOneWidget);
    await press(core, 'link.server');
    expect(addressOf(router), '/server');
    await press(core, 'link.back');
    expect(addressOf(router), '/signin');
  });

  phoneTest('a server without a household: its first run follows, with the way to another server', (core) async {
    core.server.handlers['GET /api/v1/setup'] = (_) => noContent();
    final router = await openApp(core, '/');
    await type(core, 'home.example.org');
    await press(core, 'button.server');
    await core.wait();
    expect(addressOf(router), '/setup');
    await press(core, 'link.server');
    expect(addressOf(router), '/server');
    await press(core, 'link.back');
    expect(addressOf(router), '/setup');
  });

  for (final (result, words) in [
    (ServerAnswer.none, 'Nothing answers at this address.'),
    (ServerAnswer.untrusted, 'This device does not trust the certificate'),
    (ServerAnswer.elsewhere, 'This address leads to another one.'),
    (ServerAnswer.other, 'it is not Homeganizr.'),
    (ServerAnswer.notReady, 'it is not ready.'),
  ]) {
    phoneTest('an address that is ${result.name} is said in plain words, and not kept', (core) async {
      final router = await openApp(core, '/');
      answer = () => result;
      await type(core, 'home.example.org');
      await press(core, 'button.server');
      expect(find.textContaining(words, findRichText: true), findsOneWidget);
      expect(addressOf(router), '/server');
      expect(record.origin, isNull);
      expect(vault.text, isNull);
    });
  }

  for (final (typed, words) in [
    ('', 'Type the address of your server.'),
    ('home.example.org/now', 'This is not the address of a server.'),
    ('http://home.example.org', 'must start with https'),
  ]) {
    phoneTest('"$typed" is refused before anything is asked', (core) async {
      await openApp(core, '/');
      await type(core, typed);
      await press(core, 'button.server');
      expect(find.textContaining(words, findRichText: true), findsOneWidget);
      expect(asked, isEmpty);
    });
  }

  phoneTest('a server that does not answer at the start can be changed', origin: 'https://old.example', (core) async {
    core.server.handlers['GET /api/v1/me'] = (_) => json(503, null);
    final router = await openApp(core, '/now');
    expect(find.text('Try again'), findsOneWidget);
    await core.tester.tap(find.text('Change the server'));
    await core.wait();
    expect(addressOf(router), '/server');
    await type(core, 'new.example');
    core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    await core.tester.ensureVisible(byId('button.server'));
    await core.tester.tap(byId('button.server'));
    await core.wait();
    expect(record.origin, 'https://new.example');
    expect(addressOf(router), '/signin');
  });

  group('another server while a session is kept', () {
    const old = 'https://old.example';
    const signOut = 'DELETE /api/v1/session';

    /// The old server does not say who is signed in, so the member can ask for another one.
    Future<void> askForNew(Core core) async {
      record.hear(record.carriedTo(Uri.parse(old)), [
        '__Host-homeganizr_session=a1; Path=/; Secure',
        '__Host-homeganizr_devices=d1; Path=/; Secure',
      ]);
      core.server.handlers['GET /api/v1/me'] = (_) => json(503, null);
      await openApp(core, '/now');
      await core.tester.tap(find.text('Change the server'));
      await core.wait();
      await type(core, 'new.example');
      core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
    }

    List<RequestOptions> signOuts(Core core) => [
      for (final request in core.server.sent)
        if (request.method == 'DELETE') request,
    ];

    void expectForgotten(Core core) {
      expect(record.origin, 'https://new.example');
      expect(vault.held, {'origin': 'https://new.example'});
      for (final request in core.server.sent) {
        if (request.uri.host != 'new.example') continue;
        expect(request.method, isNot('DELETE'));
        expect(request.headers['cookie'], isNull);
      }
    }

    phoneTest('the old one is asked to sign out first, and its cookies are forgotten', origin: old, (core) async {
      final held = Held();
      core.server.handlers[signOut] = held.call;
      await askForNew(core);
      await press(core, 'button.server');
      // Twice: one request.
      await press(core, 'button.server');
      expect(signOuts(core), hasLength(1));
      expect(signOuts(core).single.uri.toString(), '$old/api/v1/session');
      expect(signOuts(core).single.headers['cookie'], contains('a1'));
      expect(signOuts(core).single.followRedirects, isFalse);
      expect(record.origin, old);
      held.answer(noContent());
      await core.wait();
      await core.wait();
      expectForgotten(core);
    });

    phoneTest('a server that hangs is given up after 3 seconds', origin: old, (core) async {
      core.server.handlers[signOut] = Held().call;
      await askForNew(core);
      await press(core, 'button.server');
      await core.wait(const Duration(milliseconds: 2900));
      expect(record.origin, old);
      await core.wait(const Duration(milliseconds: 200));
      await core.wait();
      expectForgotten(core);
    });

    phoneTest('a server that cannot be reached changes nothing else', origin: old, (core) async {
      await askForNew(core);
      await press(core, 'button.server');
      await core.wait();
      expect(signOuts(core), hasLength(1));
      expectForgotten(core);
    });
  });

  phoneTest('without a session there is nothing to sign out of', origin: 'https://old.example', (core) async {
    await openApp(core, '/signin');
    await press(core, 'link.server');
    await type(core, 'new.example');
    await press(core, 'button.server');
    await core.wait();
    expect(record.origin, 'https://new.example');
    expect(core.server.requests.where((request) => request.startsWith('DELETE')), isEmpty);
  });

  phoneTest('the same address again asks who is signed in, and keeps the session', origin: homeOrigin, (core) async {
    record.hear(record.carriedTo(Uri.parse(homeOrigin)), ['__Host-homeganizr_session=a1; Path=/; Secure']);
    core.server.handlers['GET /api/v1/me'] = (_) => json(503, null);
    final router = await openApp(core, '/now');
    await core.tester.tap(find.text('Change the server'));
    await core.wait();
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
    await press(core, 'button.server');
    expect(asked, [homeOrigin]);
    expect(addressOf(router), '/now');
    expect(vault.held?['session'], 'a1');
  });

  phoneTest('a member who is signed in is not asked', origin: homeOrigin, (core) async {
    final router = await openApp(core, '/server', me: member());
    expect(addressOf(router), '/now');
  });
}
