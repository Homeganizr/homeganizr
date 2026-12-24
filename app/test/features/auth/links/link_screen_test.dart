import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homeganizr/core/session/session.dart';
import 'package:homeganizr/features/auth/links/email_links.dart';
import 'package:homeganizr/features/auth/links/link_page.dart';
import 'package:material_ui/material_ui.dart' show TextField;

import '../../password_field.dart';
import '../../support.dart';

const _requests = {
  LinkPage.confirm: 'POST /api/v1/household-confirmations/confirm',
  LinkPage.join: 'POST /api/v1/invite-acceptances',
  LinkPage.reset: 'POST /api/v1/password-resets',
};
const _password = ' correct horse ';

void main() {
  setUpAll(loadFonts);

  late final key = byId('button.submit');
  late final account = byId('button.open-account');
  late final heading = byId('heading.page');

  EmailLinks linksOf(Core core) => core.container.read(emailLinksProvider);

  /// Opens the page as a link does, with the token [token], or without one.
  Future<String Function()> openLink(
    Core core,
    LinkPage page, {
    String? token = 'secret',
    Map<String, Object?>? me,
  }) async {
    token == null ? linksOf(core).show(page.path, null) : linksOf(core).open(page.path, '#token=$token');
    final router = await openApp(core, page.path, me: me);
    return () => addressOf(router);
  }

  Future<void> send(Core core, [String password = _password]) async {
    await core.tester.enterText(find.byType(TextField), password);
    await core.tester.tap(key);
    await core.wait();
  }

  Object? sent(Core core) => bodyOf(core.server.sent.lastWhere((r) => r.method == 'POST'));
  EditableText field(Core core) => core.tester.widget(find.byType(EditableText));

  for (final page in LinkPage.values) {
    final request = _requests[page]!;

    screenTest('${page.name}: the token goes in the body only, and Now opens', (core) async {
      core.server.handlers[request] = (_) => json(201, member());
      final address = await openLink(core, page);
      expect(core.server.count(request), 0);
      expect(core.tester.getSemantics(heading), isSemantics(isFocused: true));
      await send(core);
      expect(sent(core), {'token': 'secret', 'password': _password});
      expect(address(), '/now');
      expect(core.state, isA<SignedIn>());
      final elsewhere = [
        for (final request in core.server.sent) '${request.uri} ${request.headers}',
        '${core.storage.values} ${core.state} ${address()}',
      ].join();
      for (final secret in ['secret', _password.trim()]) {
        expect(elsewhere, isNot(contains(secret)));
      }
      expect(linksOf(core).stateOf(linksOf(core).entryAt(page.path)), LinkState.absent);
    });

    screenTest('${page.name}: two presses, and Enter, send one request; the field is closed meanwhile', (core) async {
      final held = Held();
      core.server.handlers[request] = held.call;
      await openLink(core, page);
      await core.tester.tap(byId('button.password.show'));
      await core.tester.enterText(find.byType(TextField), _password);
      expect(field(core).obscureText, isFalse);
      await core.tester.tap(key);
      await core.tester.tap(key);
      await core.tester.testTextInput.receiveAction(TextInputAction.go);
      await core.wait();
      expect(core.server.count(request), 1);
      expect((field(core).readOnly, field(core).obscureText), (true, true));
      held.answer(refusal(422, page.passwordCode));
      await core.wait();
      // About the password: it is empty, open and has the focus.
      expect(find.text('Server words.'), findsOneWidget);
      expect(field(core).controller.text, '');
      expect(core.tester.getSemantics(byId('field.password')), isSemantics(isFocused: true, isReadOnly: false));
      await send(core);
      expect(core.server.count(request), 2);
      expect(sent(core), {'token': 'secret', 'password': _password});
      held.answer(refusal(429, 'too_many_attempts'));
      await core.wait();
      expect(key, findsOneWidget);
    });

    screenTest('${page.name}: after a refused password, undo does not bring it back, and the next one can be typed', (
      core,
    ) async {
      core.server.handlers[request] = (_) => refusal(422, page.passwordCode);
      await openLink(core, page);
      await typePassword(core, 'password', _password);
      await core.tester.testTextInput.receiveAction(TextInputAction.go);
      await core.wait();
      expect(core.server.count(request), 1);
      expect(await typedOnIn(core, 'password', 'the next one'), 'the next one');
      await core.tester.tap(key);
      await core.wait();
      expect(core.server.count(request), 2);
      expect(await undoneIn(core, 'password'), isEmpty);
    });

    screenTest('${page.name}: a link that the server refuses, and no link, show the plain screen', (core) async {
      core.server.handlers[request] = (_) => refusal(410, 'link_unusable');
      await openLink(core, page);
      await send(core);
      expect(core.server.count(request), 1);
      expect(find.byType(TextField), findsNothing);
      expect(core.tester.getSemantics(heading), isSemantics(isFocused: true));
      expect(linksIn(core.tester, byId('link.way-out')), hasLength(1));
      linksOf(core).open(page.path, '#token=next');
      await core.wait();
      expect(find.byType(TextField), findsOneWidget);
      linksOf(core).show(page.path, null);
      await core.wait();
      expect(find.byType(TextField), findsNothing);
      expect(byId('link.way-out'), findsOneWidget);
    });

    screenTest('${page.name}: a signed-in browser gets no form, and keeps the link', (core) async {
      final address = await openLink(core, page, me: member());
      expect(find.byType(TextField), findsNothing);
      expect(address(), page.path);
      expect(linksOf(core).stateOf(linksOf(core).entryAt(page.path)), LinkState.ready);
      await core.tester.tap(byId('link.open-account'));
      await core.wait();
      expect(address(), '/now');
      expect(core.server.count(request), 0);
    });

    screenTest('${page.name}: the server finds a session: the account opens only after a new read', (core) async {
      core.server.handlers[request] = (_) => refusal(409, 'already_signed_in');
      final address = await openLink(core, page);
      await send(core);
      expect(find.textContaining('already signed in'), findsOneWidget);
      expect(core.state, isA<SignedOut>());

      core.server.handlers['GET /api/v1/me'] = (_) => refusal(503, 'unavailable');
      await core.tester.tap(account);
      await core.wait();
      expect(find.textContaining('Could not reach the server'), findsOneWidget);

      // Nobody is signed in any more: the form is as new.
      core.server.handlers['GET /api/v1/me'] = (_) => notSignedIn();
      await core.tester.tap(account);
      await core.wait();
      expect(account, findsNothing);
      expect(key, findsOneWidget);

      await send(core);
      core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
      final asked = core.server.count('GET /api/v1/me');
      await core.tester.tap(account);
      await core.tester.tap(account);
      await core.wait();
      expect(core.server.count('GET /api/v1/me'), asked + 1);
      expect(address(), '/now');
    });

    screenTest('${page.name}: a failure keeps the form, and says nothing of its own', (core) async {
      core.server.handlers[request] = (_) => refusal(500, 'secret');
      await openLink(core, page);
      await send(core);
      expect(find.textContaining('Try again in a moment.'), findsOneWidget);
      expect(find.text('Server words.'), findsNothing);
      expect(key, findsOneWidget);
    });

    screenTest('${page.name}: a password that breaks the rule is not sent', (core) async {
      await openLink(core, page);
      await send(core, '😀' * 257);
      expect(find.textContaining('Use at most 256 characters'), findsOneWidget);
      await send(core, '');
      expect(core.tester.getSemantics(byId('field.password')), isSemantics(isFocused: true));
      if (page.isNewPassword) {
        await send(core, '😀' * 9);
        expect(find.textContaining('Use at least 10 characters'), findsOneWidget);
      }
      expect(core.server.count(request), 0);
    });

    for (final language in ['en', 'fr', 'es']) {
      coreTest('${page.name}: the words stand apart in $language', stored: {'homeganizr.language': language}, (
        core,
      ) async {
        addTearDown(core.tester.view.reset);
        core.tester.view.devicePixelRatio = 1;
        for (final size in [phone, computer]) {
          core.tester.view.physicalSize = size;
          await openLink(core, page);
          expectWordsApart(core.tester);
          linksOf(core).show(page.path, null);
          await core.wait();
          expectWordsApart(core.tester);
        }
        await core.tester.pumpWidget(const SizedBox());
      });
    }
  }

  screenTest('a session found while the request is on its way leaves the form until the answer', (core) async {
    final held = Held();
    core.server.handlers[_requests[LinkPage.confirm]!] = held.call;
    await openLink(core, LinkPage.confirm);
    await send(core);
    core.server.handlers['GET /api/v1/me'] = (_) => json(200, member());
    await core.done(core.session.refresh());
    expect(find.byType(TextField), findsOneWidget);
    held.answer(refusal(410, 'confirmation_link_unusable'));
    await core.wait();
    expect(byId('link.open-account'), findsOneWidget);
    expect(byId('link.way-out'), findsNothing);
  });

  screenTest('without a link, a member goes from /join to Now, and /reset-password offers both ways', (core) async {
    final address = await openLink(core, LinkPage.join, token: null, me: member());
    expect(address(), '/now');
    await openLink(core, LinkPage.reset, token: null, me: member());
    expect(address(), '/reset-password');
    expect(byId('link.open-account'), findsOneWidget);
    expect(byId('link.way-out'), findsOneWidget);
  });

  screenTest('Back to an earlier link: a new form for that link', (core) async {
    core.server.handlers[_requests[LinkPage.join]!] = (_) => refusal(429, 'too_many_attempts');
    await openLink(core, LinkPage.join, token: 'first');
    final first = linksOf(core).entryAt(joinPath);
    linksOf(core).open(joinPath, '#token=second');
    await core.wait();
    await send(core);
    expect(sent(core), containsPair('token', 'second'));
    linksOf(core).show(joinPath, first);
    await core.wait();
    expect(find.text('Server words.'), findsNothing);
    await send(core);
    expect(sent(core), containsPair('token', 'first'));
  });
}
