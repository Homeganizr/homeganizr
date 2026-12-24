import 'dart:async';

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
